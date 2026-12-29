//! Byte layout from FM1 Open V14 at m-vave/fm1_open@b1081066.
//! sdk/WebUpdate.js (file wrappers), app/instrument.h (structures),
//! web/engine/{sound,sequencer}.c (bounds). No SDK code or flash records.
//! Offsets below are relative to the payload, excluding its 16-byte header.
const std = @import("std");
const Crc = std.hash.Crc32;
pub const header = 16;
pub const preset_size = 223;
pub const v3_size = 4048;
pub const v4_size = 4064;
pub const tuned_size = 4264;
pub const tempo_at = 3832;
pub const name_at = 3836;
pub const seq_at = 3852;
pub const chords_at = seq_at + 4;
pub const locks_at = chords_at + 16 * 8;
pub const pages_at = 221;

pub const Source = enum(u8) {
    fm,
    bass,
    drums,
    psg,
    pluck,
    sampler,

    pub fn pads(s: Source) []const u7 {
        return switch (s) {
            .drums => &.{ 36, 38, 41, 45, 48, 37, 39, 56, 49, 46, 42 },
            .sampler => &.{ 36, 38, 37, 41, 47, 48, 42, 46 },
            else => &.{},
        };
    }
};

pub fn presetAt(track: usize) usize {
    return 8 * 64 * 4 + track * preset_size;
}
pub fn cellAt(track: usize, step: usize) usize {
    return (track * 64 + step) * 4;
}
pub fn chordAt(id: usize) usize {
    return chords_at + (id - 1) * 8;
}

pub fn read(bytes: []const u8, magic: *const [4]u8) ![]const u8 {
    const version: u32 = if (std.mem.eql(u8, magic, "FM1T")) switch (bytes.len) {
        header + preset_size => 1,
        else => return error.BadFm1Header,
    } else switch (bytes.len) {
        header + v3_size => 3,
        header + v4_size, header + tuned_size => 4,
        else => return error.BadFm1Header,
    };
    const payload = bytes[header..];
    if (!std.mem.eql(u8, bytes[0..4], magic) or std.mem.readInt(u32, bytes[4..8], .little) != version or
        std.mem.readInt(u32, bytes[8..12], .little) != payload.len) return error.BadFm1Header;
    if (std.mem.readInt(u32, bytes[12..16], .little) != Crc.hash(payload)) return error.BadFm1Checksum;
    if (version == 1) {
        try validatePreset(payload[0..preset_size]);
    } else {
        try validateProject(payload, version);
    }
    return payload;
}
pub fn finish(bytes: []u8, magic: *const [4]u8) void {
    const payload = bytes[header..];
    @memcpy(bytes[0..4], magic);
    std.mem.writeInt(u32, bytes[4..8], if (payload.len == preset_size) 1 else payload[seq_at], .little);
    std.mem.writeInt(u32, bytes[8..12], @intCast(payload.len), .little);
    std.mem.writeInt(u32, bytes[12..16], Crc.hash(payload), .little);
}

fn valid(values: []const u8, maxima: []const u8) bool {
    for (values, 0..) |v, i| if (v > maxima[i % maxima.len]) return false;
    return true;
}

fn validatePreset(p: *const [preset_size]u8) !void {
    if (p[0] > @backingInt(Source.sampler)) return error.BadFm1Data;
    const source: Source = @fromBackingInt(@intCast(p[0]));
    const program_max: u8 = switch (source) {
        .fm => 127,
        .bass => 1,
        .psg => 3,
        else => 0,
    };
    if (!valid(p[1..11], &.{ 127, program_max, 1, 100, 100, 100, 100, 1, 63, 1 }) or
        p[pages_at] > 3 or p[222] != @as(u8, if (source == .sampler) 8 else 0)) return error.BadFm1Data;
    if (source != .fm and p[8] == 1 and (p[6] > 1 or p[7] > 3)) return error.BadFm1Data;
    const d = p[11..220];
    const ok = switch (source) {
        .bass => p[2] == d[5] and valid(d[0..12], &.{ 127, 127, 127, 127, 127, 1, 127, 127, 127, 2, 127, 127 }),
        .psg => p[2] == d[0] and valid(d[0..4], &.{ 3, 31, 48, 127 }),
        .pluck => valid(d[0..4], &.{ 127, 127, 48, 127 }),
        .sampler => valid(d[0..48], &.{ 127, 48, 127, 4, 3, 127 }),
        .fm => valid(d[0..126], &.{ 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 3, 3, 7, 3, 7, 99, 1, 31, 99, 14 }) and
            valid(d[126..145], &.{ 99, 99, 99, 99, 99, 99, 99, 99, 31, 7, 1, 99, 99, 99, 99, 1, 5, 7, 48 }) and
            valid(d[145..155], &.{127}) and d[155] <= 63,
        .drums => validDrums(d),
    };
    if (!ok) return error.BadFm1Data;
}

fn validDrums(d: *const [209]u8) bool {
    // Eleven switches, followed by both variants of the kit and voices.
    if (!valid(d[0..11], &.{1})) return false;
    var at: usize = 11;
    for (0..2) |_| {
        for ([_]usize{ 8, 10, 9, 9, 9, 9, 10, 8, 8, 8, 8, 3 }, 0..) |count, part| {
            const v = d[at..][0..count];
            if (!valid(v, &.{127})) return false;
            if (part == 11) {
                if (v[2] > 2) return false;
            } else {
                if (v[if (part == 0) 6 else count - 4] > 6) return false;
                if (part >= 2 and part <= 6 and v[count - 6] > 1) return false;
            }
            at += count;
        }
    }
    return at == d.len;
}

fn validateProject(p: []const u8, version: u32) !void {
    const tempo = std.mem.readInt(u16, p[tempo_at..][0..2], .little);
    if (tempo < 30 or tempo > 300 or !valid(p[3848..3852], &.{ 127, 253, 127, 127 }) or
        p[seq_at] != version or !valid(p[seq_at + 1 .. chords_at], &.{ 50, 2, 1 })) return error.BadFm1Data;
    for (p[name_at..3848]) |c| if (c < 32 or c > 126) return error.BadFm1Data;
    if (p.len == tuned_size) {
        const tuning = p[v4_size..];
        if (!std.mem.eql(u8, tuning[0..4], "FM1T") or std.mem.findScalar(u8, tuning[4..196], 128) != null) return error.BadFm1Data;
        if (Crc.hash(tuning[0..196]) != std.mem.readInt(u32, tuning[196..200], .little)) return error.BadFm1Checksum;
    }
    for (1..17) |id| {
        const chord = p[chordAt(id)..][0..8];
        if (chord[0] == 1 or chord[0] > 8) return error.BadFm1Data;
        var last: u8 = 0;
        for (chord[1..], 1..) |pitch, i| {
            if (if (i < chord[0]) (pitch <= last or pitch > 127) else pitch != 0) return error.BadFm1Data;
            last = pitch;
        }
    }
    for (0..8) |t| {
        const preset = p[presetAt(t)..][0..preset_size];
        try validatePreset(preset);
        if (version == 4 and p[v3_size + t * 2 + 1] & 63 > 50) return error.BadFm1Data;
        const source: Source = @fromBackingInt(@intCast(preset[0]));
        const pads = source.pads();
        for (0..64) |s| {
            const cell = p[cellAt(t, s)..][0..4];
            const flags = std.mem.readInt(u16, cell[2..4], .little);
            if (cell[0] > 127 or cell[1] > 127) return error.BadFm1Data;
            if (pads.len > 0) {
                if ((cell[0] & 15) != 0 or (source == .sampler and flags > 255)) return error.BadFm1Data;
            } else {
                const id = flags & 31;
                if (id > 16 or flags & 0xc000 != 0) return error.BadFm1Data;
                if (id != 0) {
                    const chord = p[chordAt(id)..][0..8];
                    if (chord[0] == 0 or cell[0] + chord[chord[0] - 1] > 127) return error.BadFm1Data;
                }
            }
        }
    }
    var used: [8]u64 = @splat(0);
    for (0..16) |i| {
        const lock = p[locks_at + 4 * i ..][0..4];
        if (lock[0] == 255) continue;
        if (lock[0] >= 8 or lock[1] >= 64 or lock[3] >= 128) return error.BadFm1Data;
        const bit = @as(u64, 1) << @intCast(lock[1]);
        if (used[lock[0]] & bit != 0) return error.BadFm1Data;
        used[lock[0]] |= bit;
        const limits = [_]u8{ 145, 12, 1, 4, 4, 48 };
        if (lock[2] >= limits[p[presetAt(lock[0])]]) return error.BadFm1Data;
    }
}
