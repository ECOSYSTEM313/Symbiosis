const std = @import("std");
const t = std.testing;
const w = @import("workbench.zig");
const fmt = @import("workbench_format.zig");
const Track = @import("../rack/track.zig");
const Clip = Track.Clip;
const ticks = Track.ticks_per_step;

fn newClip(steps: u16) !*Clip {
    const clip = try t.allocator.create(Clip);
    clip.* = .{ .sequencer = false, .steps = steps };
    return clip;
}
fn note(clip: *Clip, start: u32, pitch: u7, length: u32, chance: u7) !void {
    try t.expect(clip.add(.{ .start = start * ticks, .pitch = pitch, .length = length, .velocity = 88, .chance = chance, .lane = 0 }));
}

test "FM1 Workbench reads a reference-encoded bass timbre and preserves unrelated patch parameters" {
    // Synthetic input serialized by sdk/WebUpdate.js timbreFile at b1081066.
    var file: [239]u8 = @splat(0);
    file[0..16].* = .{ 70, 77, 49, 84, 1, 0, 0, 0, 223, 0, 0, 0, 0xa3, 0x01, 0xb6, 0xd0 };
    file[16..27].* = .{ 1, 100, 1, 1, 0, 0, 0, 0, 0, 0, 1 };
    file[27..39].* = .{ 71, 33, 42, 19, 99, 1, 64, 88, 102, 1, 115, 7 };
    file[236..239].* = .{ 0xb7, 1, 0 };
    var values = try w.decode(&file);
    try t.expectEqual([8]u8{ 71, 33, 42, 19, 99, 127, 102, 115 }, values);
    try t.expectEqual(file, try w.encode(values, &file));
    try t.expectEqual(1, (try w.decodePatch(&file)).voices);
    const poly = try w.encodePatch(values, 8, &file);
    try t.expectEqual(4, (try w.decodePatch(&poly)).voices);
    try t.expectEqual(poly, try w.encode(values, &poly));
    try t.expectEqual(file, try w.encodePatch(values, 1, &poly));
    try t.expectError(error.InvalidFm1Control, w.encodePatch(values, 9, null));
    values[0] = 17;
    values[5] = 63;
    const changed = try w.encode(values, &file);
    try t.expectEqual(0, changed[18]);
    try t.expectEqual(0, changed[32]);
    try t.expectEqualSlices(u8, file[33..], changed[33..]);
    values[5] = 64;
    try t.expectEqual(127, (try w.decode(&(try w.encode(values, &file))))[5]);
    values[0] = 128;
    try t.expectError(error.InvalidFm1Control, w.encode(values, null));
}

test "FM1 Workbench rejects truncated files, invalid wave and program pairs, non-bass timbres and damaged checksums" {
    var file = try w.encode(w.defaults, null);
    for (0..file.len) |n| try t.expectError(error.BadFm1Header, w.decode(file[0..n]));
    file[5] = 1;
    try t.expectError(error.BadFm1Header, w.decode(&file));
    file[5] = 0;
    file[18] ^= 1;
    try t.expectError(error.BadFm1Checksum, w.decode(&file));
    fmt.finish(&file, "FM1T");
    try t.expectError(error.BadFm1Data, w.decode(&file));
    @memset(file[16..], 0);
    fmt.finish(&file, "FM1T");
    try t.expectError(error.NotFm1Bass, w.decode(&file));
    try t.expectError(error.NotFm1Bass, w.encode(w.defaults, &file));
}

test "FM1 Workbench exports played pitches, ties, gates, chord shapes and probability to any of eight rows" {
    const c = try newClip(64);
    defer t.allocator.destroy(c);
    const loaded = try newClip(16);
    defer t.allocator.destroy(loaded);
    for ([_]u7{ 67, 60, 64 }) |pitch| try note(c, 0, pitch, ticks / 2, 50);
    try note(c, 4, 36, ticks * 2 + ticks / 4, 100);
    try note(c, 63, 127, ticks, 100);
    var v = w.defaults;
    v[0] = 7;
    const file = try w.writeTrack(null, 7, c, 129, v);
    try t.expectEqual(4080, file.len);
    const info = try w.readTrack(file.bytes(), 7, loaded);
    try t.expectEqual(129, info.tempo);
    try t.expectEqual(v, info.values.?);
    try t.expectEqual(4, info.voices);
    try t.expectEqual(64, loaded.steps);
    try t.expectEqual(5, loaded.count);
    try t.expectEqual(60, loaded.played[0].pitch);
    try t.expectEqual(64, loaded.played[1].pitch);
    try t.expectEqual(67, loaded.played[2].pitch);
    try t.expectEqual(50, loaded.played[2].chance);
    try t.expect(loaded.played[0].chance_group > 0);
    try t.expectEqual(loaded.played[0].chance_group, loaded.played[2].chance_group);
    try t.expectEqual(ticks * 2 + ticks / 4, loaded.played[3].length);
    try t.expectEqual(63 * ticks, loaded.played[4].start);
    try t.expectEqual(ticks, loaded.played[4].length);
    try t.expectEqualSlices(u8, file.bytes(), (try w.writeTrack(file.bytes(), 7, loaded, 30, v)).bytes());
    _ = try w.readTrack(file.bytes(), 0, loaded);
    try t.expectEqual(0, loaded.count);
}

test "FM1 Workbench v3, v4 and tuned project edits preserve neighboring steps, shared chords, locks and tuning" {
    const c = try newClip(32);
    defer t.allocator.destroy(c);
    try note(c, 0, 48, ticks, 100);
    try note(c, 0, 60, ticks, 100);
    const first = try w.writeTrack(null, 1, c, 140, null);
    c.steps = 48;
    c.played[1].pitch = 55;
    for ([_]usize{ 4048, 4064, 4264 }) |size| {
        var template = first;
        template.len = fmt.header + size;
        const p = template.data[fmt.header..template.len];
        const seq = fmt.seq_at;
        p[seq] = if (size == 4048) 3 else 4;
        p[seq + 1] = 20;
        p[fmt.locks_at..][0..4].* = .{ 0, 0, 3, 98 };
        p[fmt.cellAt(0, 62) + 1] = 99;
        p[fmt.cellAt(0, 0) + 3] = 0x20;
        if (size == 4264) {
            @memcpy(p[4064..4068], "FM1T");
            p[4096] = 13;
            std.mem.writeInt(u32, p[4260..4264], std.hash.Crc32.hash(p[4064..4260]), .little);
        }
        fmt.finish(template.data[0..template.len], "FM1P");
        const output = try w.writeTrack(template.bytes(), 0, c, 235, null);
        try t.expectEqual(template.len, output.len);
        const out = output.bytes()[16..];
        try t.expectEqualSlices(u8, p[48 * 4 .. 2048], out[48 * 4 .. 2048]);
        try t.expectEqual(0x20, out[3] & 0x20);
        try t.expectEqualSlices(u8, p[fmt.presetAt(1)..fmt.chordAt(2)], out[fmt.presetAt(1)..fmt.chordAt(2)]);
        try t.expectEqualSlices(u8, p[fmt.chordAt(3)..], out[fmt.chordAt(3)..]);
        const edited = try newClip(16);
        defer t.allocator.destroy(edited);
        const old = try w.readTrack(output.bytes(), 1, edited);
        try t.expectEqual(140, old.tempo);
        try t.expectEqual(20, old.swing);
        try t.expectEqual(60, edited.played[1].pitch);
        _ = try w.readTrack(output.bytes(), 0, edited);
        try t.expectEqual(55, edited.played[1].pitch);
        try t.expectEqual(48, edited.steps);
    }
}

test "FM1 Workbench checks inner tuning CRC, chord references and every preset before touching the destination" {
    const c = try newClip(16);
    defer t.allocator.destroy(c);
    var file = try w.writeTrack(null, 3, c, 120, null);
    file.len = 4280;
    // Workbench tunedProject(projectFile payload) produced these checksums.
    file.data[8..16].* = .{ 0xa8, 0x10, 0, 0, 0xbf, 0xa1, 0xd8, 0x67 };
    @memcpy(file.data[4080..4084], "FM1T");
    file.data[4276..4280].* = .{ 0x49, 0x40, 0xdb, 0x18 };
    _ = try w.readTrack(file.bytes(), 3, c);
    try note(c, 0, 47, ticks, 100);
    file.data[4100] = 3;
    fmt.finish(&file.data, "FM1P");
    try t.expectError(error.BadFm1Checksum, w.readTrack(file.bytes(), 0, c));
    file.data[4100] = 0;
    file.data[18] = 31;
    fmt.finish(&file.data, "FM1P");
    try t.expectError(error.BadFm1Data, w.readTrack(file.bytes(), 1, c));
    file.data[18] = 0;
    file.data[16 + fmt.presetAt(7)] = 255;
    fmt.finish(&file.data, "FM1P");
    try t.expectError(error.BadFm1Data, w.readTrack(file.bytes(), 2, c));
    try t.expectEqual(1, c.count);
    try t.expectEqual(47, c.played[0].pitch);
}

test "FM1 Workbench edits notes for all six engines without converting engine data" {
    const c = try newClip(16);
    defer t.allocator.destroy(c);
    const file = try w.writeTrack(null, 0, c, 120, null);
    for (std.enums.values(w.Source)) |source| {
        var template = file;
        const p = template.data[16..template.len];
        const preset = p[fmt.presetAt(2)..][0..223];
        @memset(preset, 0);
        preset[0] = @backingInt(source);
        if (source == .sampler) preset[222] = 8;
        const pads = source.pads();
        if (pads.len > 0) @memset(p[fmt.cellAt(2, 0)..fmt.cellAt(3, 0)], 0);
        fmt.finish(template.data[0..template.len], "FM1P");
        c.count = 0;
        const pitch: u7 = if (pads.len > 0) pads[pads.len - 1] else 57;
        try note(c, 0, pitch, ticks / 2, 75);
        if (source != .bass) try t.expectError(error.NotFm1Bass, w.writeTrack(template.bytes(), 2, c, 120, w.defaults));
        const edited = try w.writeTrack(template.bytes(), 2, c, 120, null);
        const info = try w.readTrack(edited.bytes(), 2, c);
        try t.expectEqual(source, info.source);
        try t.expectEqual(source == .bass, info.values != null);
        try t.expectEqual(1, c.count);
        try t.expectEqual(pitch, c.played[0].pitch);
        try t.expectEqual(75, c.played[0].chance);
        try t.expectEqual(if (pads.len > 0) @as(u2, 3) else 0, c.played[0].lane);
    }
}

test "FM1 Workbench refuses incompatible piano roll edits without dropping notes" {
    const c = try newClip(24);
    defer t.allocator.destroy(c);
    try t.expectError(error.Fm1ClipLength, w.writeTrack(null, 0, c, 90, null));
    c.steps = 16;
    c.sequencer = true;
    try t.expectError(error.Fm1UnsupportedSequencer, w.writeTrack(null, 0, c, 90, null));
    c.sequencer = false;
    try t.expectError(error.Fm1TempoRange, w.writeTrack(null, 0, c, 301, null));
    try note(c, 0, 44, ticks, 100);
    c.played[0].start = 7;
    try t.expectError(error.Fm1OffGrid, w.writeTrack(null, 0, c, 90, null));
    c.played[0].start = 0;
    c.played[0].repeats = 2;
    try t.expectError(error.Fm1UnsupportedNote, w.writeTrack(null, 0, c, 90, null));
    c.played[0].repeats = 1;
    try note(c, 0, 48, ticks / 2, 100);
    try t.expectError(error.Fm1StepConflict, w.writeTrack(null, 0, c, 90, null));
    c.played[1].length = ticks;
    for (0..7) |i| try note(c, 0, @intCast(50 + i), ticks, 100);
    try t.expectError(error.Fm1ChordLimit, w.writeTrack(null, 0, c, 90, null));
}

test "FM1 Workbench packs and restores all engine types without rewriting notes, tuning or the destination page count" {
    const c = try newClip(48);
    defer t.allocator.destroy(c);
    const base = try w.writeTrack(null, 5, c, 199, null);
    const original = try w.extract(base.bytes(), 5);
    for (std.enums.values(w.Source)) |source| {
        var patch: [w.timbre_size]u8 = @splat(0);
        patch[16] = @backingInt(source);
        patch[17] = 98;
        patch[236] = 0xac;
        patch[237] = 1;
        if (source == .sampler) patch[238] = 8;
        fmt.finish(&patch, "FM1T");
        const edited = try w.replace(base.bytes(), 5, &patch);
        const copy = try w.extract(edited.bytes(), 5);
        try t.expectEqual(3, copy[237]);
        try t.expectEqualSlices(u8, patch[16..237], copy[16..237]);
        try t.expectEqual(patch[238], copy[238]);
        const restored = try w.replace(edited.bytes(), 5, &original);
        try t.expectEqualSlices(u8, base.bytes(), restored.bytes());
    }
    var drum: [w.timbre_size]u8 = @splat(0);
    drum[16] = @backingInt(w.Source.drums);
    fmt.finish(&drum, "FM1T");
    var locked = base;
    locked.data[16 + fmt.locks_at ..][0..4].* = .{ 5, 1, 0, 39 };
    fmt.finish(locked.data[0..locked.len], "FM1P");
    try t.expectError(error.Fm1IncompatibleLocks, w.replace(locked.bytes(), 5, &drum));
    try t.expectEqualSlices(u8, locked.bytes(), (try w.replace(locked.bytes(), 5, &original)).bytes());
    try note(c, 2, 50, ticks, 100);
    try note(c, 2, 53, ticks, 100);
    const poly = try w.writeTrack(null, 5, c, 120, null);
    try t.expectEqual(0, (try w.extract(poly.bytes(), 5))[26]);
    try t.expectError(error.Fm1IncompatiblePattern, w.replace(poly.bytes(), 5, &drum));
    const mono = try w.writeTrack(base.bytes(), 5, c, 120, null);
    try t.expectEqual(1, (try w.extract(mono.bytes(), 5))[26]);
    drum[50] ^= 1;
    try t.expectError(error.BadFm1Checksum, w.replace(base.bytes(), 5, &drum));
}

test "FM1 Workbench reserves the sixteen shapes of other rows including hidden pages" {
    const c = try newClip(64);
    defer t.allocator.destroy(c);
    for (0..16) |k| {
        try note(c, @intCast(k + 48), 48, ticks, 100);
        try note(c, @intCast(k + 48), @intCast(49 + k), ticks, 100);
    }
    const base = try w.writeTrack(null, 0, c, 120, null);
    c.steps = 16;
    c.count = 0;
    const hidden = try w.writeTrack(base.bytes(), 0, c, 120, null);
    try note(c, 0, 60, ticks, 100);
    try note(c, 0, 77, ticks, 100);
    try t.expectError(error.Fm1ChordLimit, w.writeTrack(hidden.bytes(), 1, c, 120, null));
    c.played[1].pitch = 76;
    const reused = try w.writeTrack(hidden.bytes(), 1, c, 120, null);
    try t.expectEqualSlices(u8, hidden.bytes()[16 + fmt.chords_at ..], reused.bytes()[16 + fmt.chords_at ..]);
    try t.expectEqualSlices(u8, hidden.bytes()[16 .. 16 + 256], reused.bytes()[16 .. 16 + 256]);
}
