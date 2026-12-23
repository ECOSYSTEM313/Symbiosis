const std = @import("std");
const e = @import("engine.zig");
const p = @import("catalog.zig");

test "entire catalog validates on supported scales and transformations" {
    const scales = [_]e.Scale{ &e.scales.major, &e.scales.harmonic_minor, &e.scales.dorian, &e.scales.major_pentatonic, &e.scales.whole_tone, &e.scales.octatonic, &e.scales.chromatic };
    const triad = [_]i8{ 0, 2, 4 };
    const quartet = [_]i8{ 0, 1, 2, 3 };
    for (p.all) |pat| {
        for (scales) |scale| {
            for ([_]e.Transform{ .prime, .retrograde, .inversion, .retrograde_inversion }) |transform| {
                for ([_]e.Traversal{ .forward, .ping_pong }) |traversal| {
                    var g = try e.Generator.init(.{
                        .scale = scale,
                        .root_midi = 60,
                        .pattern = pat,
                        .transform = transform,
                        .traversal = traversal,
                        .cycles = 3,
                        .chord_degrees = if (pat.min_chord_tones >= 4) &quartet else &triad,
                    });
                    var count: usize = 0;
                    while (g.next()) |event| {
                        const pc: u7 = @intCast(@mod(event.raw_midi - 60, 12));
                        try std.testing.expect(std.mem.indexOfScalar(u7, scale, pc) != null);
                        count += 1;
                    }
                    try std.testing.expectEqual(g.traversalLength() * 3, count);
                    g.reset();
                    try std.testing.expect(g.next() != null);
                }
            }
        }
    }
}

test "Alberti uses chord degrees and parent scale" {
    var g = try e.Generator.init(.{ .scale = &e.scales.major, .root_midi = 60, .pattern = p.alberti, .chord_degrees = &.{ 0, 2, 4 } });
    for ([_]u7{ 60, 67, 64, 67 }) |expected| try std.testing.expectEqual(@as(?u7, expected), g.next().?.midi);
    try std.testing.expect(g.next() == null);
}

test "actual octave works in pentatonic and heptatonic scales" {
    for ([_]e.Scale{ &e.scales.major, &e.scales.minor_pentatonic }) |scale| {
        var g = try e.Generator.init(.{ .scale = scale, .root_midi = 60, .pattern = p.murky });
        for ([_]u7{ 60, 72, 60, 72 }) |expected| try std.testing.expectEqual(@as(?u7, expected), g.next().?.midi);
    }
}

test "negative degree and correct retrograde inversion" {
    var g = try e.Generator.init(.{ .scale = &e.scales.major, .root_midi = 60, .pattern = p.scalar_4, .transform = .retrograde_inversion, .cycles = 2 });
    for ([_]u7{ 55, 57, 59, 60, 53, 55, 57, 59 }) |expected| try std.testing.expectEqual(@as(?u7, expected), g.next().?.midi);
}

test "ping pong does not duplicate endpoints" {
    var g = try e.Generator.init(.{ .scale = &e.scales.major, .root_midi = 60, .pattern = p.scalar_4, .traversal = .ping_pong, .cycles = 1 });
    for ([_]i64{ 0, 1, 2, 3, 2, 1 }) |expected| try std.testing.expectEqual(expected, g.next().?.degree);
    try std.testing.expect(g.next() == null);
}

test "invalid scales and insufficient chord tones rejected" {
    try std.testing.expectError(error.EmptyScale, e.Generator.init(.{ .scale = &.{}, .root_midi = 60, .pattern = p.scalar_4 }));
    try std.testing.expectError(error.InvalidScale, e.Generator.init(.{ .scale = &.{ 0, 4, 4 }, .root_midi = 60, .pattern = p.scalar_4 }));
    try std.testing.expectError(error.TooFewChordTones, e.Generator.init(.{ .scale = &e.scales.major, .root_midi = 60, .pattern = p.seventh_up, .chord_degrees = &.{ 0, 2, 4 } }));
}

test "MIDI range rejection and octave folding" {
    var g = try e.Generator.init(.{ .scale = &e.scales.major, .root_midi = 125, .pattern = p.murky });
    try std.testing.expectEqual(@as(?u7, 125), g.next().?.midi);
    try std.testing.expectEqual(@as(?u7, null), g.next().?.midi);
    var h = try e.Generator.init(.{ .scale = &e.scales.major, .root_midi = 125, .pattern = p.murky, .range_policy = .octave_fold });
    _ = h.next();
    try std.testing.expectEqual(@as(?u7, 125), h.next().?.midi);
}

test "caller-owned scale-length dependent full octave cells" {
    var buf: [13]i8 = undefined;
    const degrees = try e.fillOctavePattern(&buf, 5, .leap_and_fill);
    try std.testing.expectEqualSlices(i8, &.{ 0, 5, 4, 3, 2, 1 }, degrees);
}
