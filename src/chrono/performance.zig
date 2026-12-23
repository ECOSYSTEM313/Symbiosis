//! Temporary transformations of scheduled attacks. No bank mutations, random
//! stream, score compilation or allocation on the process thread.
const std = @import("std");
const music = @import("chrono");
const Pattern = @import("pattern.zig");
const Settings = music.Settings;
const Attack = Pattern.Attack;

pub fn role(p: *const Pattern, lane: usize) Pattern.Role {
    if (p.score.partFor(lane)) |part| {
        if (p.score.config.mode != .preset) return .melody;
        return ([_]Pattern.Role{ .bass, .chords, .melody, .melody, .drums })[part];
    }
    return p.tracks[lane].role;
}

pub fn dropMask(p: *const Pattern) u16 {
    var mask: u16 = 0;
    for (p.tracks[0..p.count], 0..) |track, i| {
        if (drops(p, i)) mask |= @as(u16, 1) << track.channel;
    }
    return mask;
}
pub fn drops(p: *const Pattern, lane: usize) bool {
    return switch (role(p, lane)) {
        .bass, .drums => true,
        else => false,
    };
}

/// Keep candidates in the same ordered window as ordinary attacks. The
/// gesture can arrive between two hits in the very same audio buffer.
pub fn addRoll(p: *const Pattern, s: Settings, lane: usize, index: i64, base: i64, audible: ?bool, out: *Pattern.Attacks) void {
    if (s.bypass or !p.allowsDrum(lane, 3) or !(audible orelse p.audible(lane)) or Pattern.density(s, lane) == 0) return;
    const local = index - base;
    if (p.cells[lane][p.at(s, lane, local).step].manual) return;
    const unit = music.ppq / 8;
    const start = s.tick(index);
    const end = s.tick(index + 1);
    var tick = start + @mod(-start, unit);
    while (tick < end) : (tick += unit) {
        if (out.count == out.items.len) break;
        if (p.score.owns(lane) and !p.score.drumsAt(tick - base * music.ticks_per_step)) continue;
        out.push(.{ .roll = true, .lane = @intCast(lane), .drum = true, .independent = true, .tick = tick, .end = tick + 77, .note = .{ .channel = p.tracks[lane].channel, .pitch = p.drumKey(lane, 3), .velocity = if (@mod(tick, 480) == 0) 96 else 60 } });
    }
}

fn reflect(pitch: u7, kind: Pattern.Role, octave: i3) u7 {
    // Fixed D-axis registers for unscored parts. Shift the center with
    // the track octave so a doubled melody stays in the higher register.
    const sum: i32 = switch (kind) {
        .melody => 136,
        .bass => 88,
        .chords => 124,
        .drums => unreachable,
    };
    const q = sum + 24 * @as(i32, octave) - pitch;
    return @intCast(if (q < 0) @mod(q, 12) else if (q > 127) 127 - @mod(127 - q, 12) else q);
}

fn transform(p: *const Pattern, s: Settings, base: i64, a: *Attack) bool {
    if (a.lane >= p.count) return false;
    const f = s.performance;
    const kind = role(p, a.lane);
    const drum = kind == .drums;
    if (f.drop and (drum or kind == .bass)) return false;
    if (a.roll and !f.roll) return false;
    if (f.roll and !a.manual and p.allowsDrum(a.lane, 3)) {
        if (!a.roll and p.isHat(a.lane, a.note.pitch)) return false;
        a.independent = true;
    }
    if (!a.manual and !drum) {
        const scored = p.score.owns(a.lane);
        const study = scored and p.score.config.mode == .study;
        if (f.thin > 0 and kind == .melody and !study) {
            // A chord or linked group has a single decision per lane/tick.
            const period = if (scored) p.score.phrase else @as(i64, p.lanes[a.lane].steps(s)) * music.ticks_per_step;
            const phase: u64 = @intCast(@mod(a.tick - base * music.ticks_per_step, period));
            const rank = a.rank orelse @as(u7, @intCast(music.engines.rhythm.randomKey(s.seed, a.lane, phase, 0x5448494e) % 100));
            if (rank < f.thin) return false;
        }
        if (f.mirror) mirror(p, a);
    }
    if (!drum and f.gate != 85) {
        const length = @divTrunc((a.end - a.tick) * (@as(i64, f.gate) + 15) + 50, 100);
        a.end = a.tick + @max(1, length);
    }
    if (f.accent != 40) a.note.velocity = @intCast(std.math.clamp(@as(i16, a.note.velocity) + f.accent - 40, 1, 127));
    return true;
}

/// Turn one note over, like the mirrored score or a fixed axis elsewhere.
pub fn mirror(p: *const Pattern, a: *Attack) void {
    const kind = role(p, a.lane);
    if (kind == .drums) return;
    a.note.pitch = if (p.score.owns(a.lane) and !a.manual) a.mirror_pitch orelse a.note.pitch else reflect(a.note.pitch, kind, p.tracks[a.lane].octave);
}

/// Whether a note of this moment already has the key. Roll hats can meet a
/// hat that a pad moved, and a mirror can fold two voices onto one pitch.
pub fn taken(group: []const Attack, a: *const Attack) bool {
    for (group) |b| if (b.tick == a.tick and b.note.pitch == a.note.pitch and b.note.channel == a.note.channel) return true;
    return false;
}

/// Filter before cutGroup. A skipped note must not cut the previous tail.
pub fn apply(p: *const Pattern, s: Settings, base: i64, group: []Attack) []const Attack {
    var used: usize = 0;
    for (group) |*a| {
        if (!transform(p, s, base, a) or taken(group[0..used], a)) continue;
        group[used] = a.*;
        used += 1;
    }
    return group[0..used];
}

test "Dark Techno bars 9 to 12 match the Perform sketch and the written mirror" {
    const Score = @import("score.zig");
    var p = Pattern{};
    var other = Pattern{};
    try std.testing.expect(Score.apply(&p, .{}));
    try std.testing.expect(Score.apply(&other, .{ .mirror = true }));
    try std.testing.expect(p.score.can_mirror);
    const effects = [_]music.Performance{ .{}, .{ .thin = 50 }, .{ .drop = true }, .{ .roll = true }, .{ .mirror = true }, .{ .drop = true, .roll = true } };
    for (effects, [_]usize{ 169, 137, 80, 257, 169, 80 }) |effect, want| {
        const s = Settings{ .performance = effect };
        var count: usize = 0;
        for (128..192) |i| {
            const step: i64 = @intCast(i);
            var batch = Pattern.Attacks{};
            p.attacks(s, step, 0, &batch);
            addRoll(&p, s, 3, step, 0, null, &batch);
            const notes = apply(&p, s, 0, batch.items[0..batch.count]);
            count += notes.len;
            if (effect.mirror) {
                var expected = Pattern.Attacks{};
                other.attacks(.{}, step, 0, &expected);
                try std.testing.expectEqual(expected.count, notes.len);
                for (notes) |n| {
                    for (expected.slice()) |alt| {
                        if (alt.tick == n.tick and alt.end == n.end and std.meta.eql(n.note, alt.note)) break;
                    } else return error.MirrorMismatch;
                }
            }
        }
        try std.testing.expectEqual(want, count);
    }
}

test "manual steps, drum mutes and Study survive live transformations" {
    var p = Pattern{};
    const s = Settings{ .performance = .{ .thin = 100, .mirror = true, .roll = true, .gate = 0, .accent = 80 } };
    p.edit(s, .{ .lane = 0, .step = 0 }, .lock, 1, 0);
    p.cells[3][0].manual = true;
    var batch = Pattern.Attacks{};
    addRoll(&p, s, 3, 0, 0, null, &batch);
    p.lanes[3].mute = true;
    addRoll(&p, s, 3, 1, 0, null, &batch);
    try std.testing.expectEqual(0, batch.count);
    p.attacks(s, 0, 0, &batch);
    const first = batch.items[0];
    try std.testing.expect(first.manual);
    const result = apply(&p, s, 0, batch.items[0..batch.count]);
    try std.testing.expectEqual(first.note.pitch, result[0].note.pitch);
    try std.testing.expectEqual(@divTrunc(first.end * 15 + 50, 100), result[0].end);
    try std.testing.expectEqual(@min(127, @as(u16, first.note.velocity) + 40), result[0].note.velocity);
    var quiet = s;
    quiet.performance.accent = 0;
    batch.items[0].note.velocity = 1;
    try std.testing.expectEqual(1, apply(&p, quiet, 0, batch.items[0..1])[0].note.velocity);
    p = .{};
    try std.testing.expect(@import("score.zig").apply(&p, .{ .mode = .study }));
    p.attacks(.{}, 0, 0, &batch);
    const before = batch.items[0];
    const study = apply(&p, s, 0, batch.items[0..batch.count]);
    try std.testing.expect(study.len > 0 and study.len == batch.count);
    try std.testing.expectEqual(before.note.pitch, study[0].note.pitch);
}

test "Roll follows a second kit's channel, remapped hat and mute" {
    var p = Pattern{};
    var s = Settings{};
    while (p.count < 8) _ = p.add();
    const kit = p.editKit(7);
    kit.load(&s, 23);
    kit.voices[3].key = 49;
    var batch = Pattern.Attacks{};
    addRoll(&p, s, 7, 0, 0, null, &batch);
    try std.testing.expect(batch.count >= 2);
    for (batch.slice()) |a| {
        try std.testing.expectEqual(49, a.note.pitch);
        try std.testing.expectEqual(p.tracks[7].channel, a.note.channel);
    }
    batch.count = 0;
    kit.voices[3].mute = true;
    addRoll(&p, s, 7, 0, 0, null, &batch);
    try std.testing.expectEqual(0, batch.count);
}
