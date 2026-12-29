// SPDX-License-Identifier: AGPL-3.0-or-later
//! Tracker+ CE full-size sample instruments. Explicit little-endian offsets
//! keep ARM-specific padding and runtime addresses out of host structures.
const std = @import("std");
pub const Wave = @import("wave.zig");
const read = Wave.read;
const put = Wave.put;
const Allocator = std.mem.Allocator;

pub const pcm_start = 392;
const instrument_len = 372;
pub const Mode = enum(u8) { oneshot, forward, backward, pingpong, slice, beat, wavetable, granular };
pub const Settings = struct {
    mode: Mode = .oneshot,
    stream: bool = false,
    mono: bool = false,
    volume: u8 = 50,
    pan: u8 = 50,
    tune: i8 = 0,
    fine: i8 = 0,
    loop: ?[2]u32 = null, // first and one-past-last frames in the source WAV
    slices: u8 = 0,
    use_cues: bool = false,
};

pub const Name = struct {
    bytes: [32]u8 = @splat(0),
    pub fn from(raw: []const u8) Name {
        var name = Name{};
        var n: usize = 0;
        for (raw) |v| {
            if (n >= 31) break;
            if (n == 0 and (v == ' ' or v == '.')) continue;
            // The SD-card name and the instrument title use the same stem.
            name.bytes[n] = if (v < 32 or v > 126 or std.mem.findScalar(u8, "\\/:*?\"<>|", v) != null) '_' else v;
            n += 1;
        }
        while (n > 0 and (name.bytes[n - 1] == ' ' or name.bytes[n - 1] == '.')) {
            n -= 1;
            name.bytes[n] = 0;
        }
        if (n == 0) @memcpy(name.bytes[0..6], "Sample");
        return name;
    }
    pub fn text(name: *const Name) []const u8 {
        return std.mem.sliceTo(&name.bytes, 0);
    }
};

fn fraction(index: usize, frames: usize) u16 {
    return @intCast((@as(u64, index) * 65535 + frames / 2) / frames);
}

fn setSlices(meta: []u8, w: Wave, settings: Settings) !void {
    var starts: [48]u16 = @splat(0);
    var n: usize = settings.slices;
    if (settings.use_cues) {
        if (n != 0) return error.ConflictingSlices;
        const cue = w.cue orelse return error.MissingCuePoints;
        if (cue.len < 4 or (cue.len - 4) % 24 != 0 or (cue.len - 4) / 24 != read(u32, cue, 0)) return error.BadCueChunk;
        const count = (cue.len - 4) / 24;
        if (count == 0 or count > starts.len) return error.SliceCount;
        n = 1; // The first slice always starts at the beginning.
        for (0..count) |i| {
            const point = cue[4 + 24 * i ..][0..24];
            if (!std.mem.eql(u8, point[8..12], "data") or read(u32, point, 12) != 0 or
                read(u32, point, 16) != 0) return error.UnsupportedCueReference;
            const frame = read(u32, point, 20);
            if (frame == 0) continue;
            if (frame >= w.frames) return error.InvalidCueFrame;
            if (n == starts.len) return error.SliceCount;
            starts[n] = fraction(frame, w.frames);
            n += 1;
        }
        std.mem.sort(u16, starts[0..n], {}, std.sort.asc(u16));
    } else {
        if (n < 2 or n > starts.len) return error.SliceCount;
        for (0..n) |i| starts[i] = fraction(i, n);
    }
    if (n < 2 or n > w.targetFrames()) return error.SliceCount;
    var last: usize = 0;
    for (starts[0..n], 0..) |pos, i| {
        const frame = (@as(u64, pos) * w.targetFrames() + 32767) / 65535;
        if ((i > 0 and frame <= last) or frame >= w.targetFrames()) return error.SlicesTooClose;
        put(u16, meta, 264 + 2 * i, pos);
        last = @intCast(frame);
    }
    meta[360] = @intCast(n);
}

fn fill(out: []u8, w: Wave, title: Name, settings: Settings) !void {
    if (settings.volume > 100 or settings.pan > 100 or @abs(settings.tune) > 24 or @abs(settings.fine) > 100)
        return error.InstrumentRange;
    @memset(out, 0);
    // CE 24e7d40 writes CORE_VER_1 as its fourth writer-version byte.
    out[0..12].* = .{ 'T', 'I', 1, 0, 1, 2, 0, 1, 9, 9, 9, 9 };
    put(u16, out, 12, instrument_len);
    const meta = out[16..388];
    meta[0] = 1;
    @memcpy(meta[5..37], &title.bytes);
    put(u32, meta, 44, @intCast(w.targetFrames()));
    put(u16, meta, 48, 2048);
    if (settings.stream) meta[59] = 'S';
    meta[60] = @backingInt(settings.mode);
    put(u16, meta, 64, 1);
    put(u16, meta, 66, 65534);
    put(u16, meta, 68, 65535);
    const slicing = settings.mode == .slice or settings.mode == .beat;
    if (!slicing and (settings.slices > 0 or settings.use_cues)) return error.ConflictingSlices;
    switch (settings.mode) {
        .wavetable, .granular => return error.UnsupportedMode,
        .slice, .beat => try setSlices(meta, w, settings),
        else => {},
    }
    if (settings.loop) |loop| {
        if (slicing or settings.mode == .oneshot) return error.LoopModeRequired;
        if (loop[0] >= loop[1] or loop[1] > w.frames) return error.InvalidLoopFrames;
        const a = @max(1, fraction(loop[0], w.frames));
        const b = @min(65534, fraction(loop[1], w.frames));
        if (a >= b) return error.InvalidLoopFrames;
        put(u16, meta, 64, a);
        put(u16, meta, 66, b);
    }
    const unity: u32 = @bitCast(@as(f32, 1));
    for (0..6) |i| {
        const env = 76 + 20 * i;
        put(u32, meta, env, unity);
        put(u16, meta, env + 6, if (i == 0) 10 else 3000);
        put(u32, meta, env + 12, unity);
        put(u16, meta, env + 16, 1000);
        meta[env + 19] = @intFromBool(i == 0);
        const lfo = 196 + 8 * i;
        meta[lfo] = 2;
        put(u32, meta, lfo + 4, @bitCast(@as(f32, 0.5)));
    }
    put(u32, meta, 244, unity);
    meta[254] = @bitCast(settings.tune);
    meta[255] = @bitCast(settings.fine);
    meta[256] = settings.volume;
    put(u16, meta, 260, settings.pan);
    put(u16, meta, 362, 441);
    meta[370] = 16;
    put(u32, out, 388, std.hash.Crc32.hash(out[0..388]));
}

pub const Packed = struct { file: []u8, clipped: usize };
pub fn pack(a: Allocator, wav: []const u8, title: Name, settings: Settings) !Packed {
    const w = try Wave.parse(wav);
    const channels = if (settings.mono) 1 else w.channels;
    const length = pcm_start + w.targetFrames() * channels * 2;
    if (length > Wave.limit) return error.FileTooLarge;
    const bytes = try a.alloc(u8, length);
    errdefer a.free(bytes);
    try fill(bytes[0..pcm_start], w, title, settings);
    return .{ .file = bytes, .clipped = try w.planar(a, bytes[pcm_start..], settings.mono) };
}

pub const Info = struct {
    version: u8,
    name: Name,
    frames: usize,
    channels: u8,
    crc: enum { absent, valid, mismatch },
    mode: Mode,
    stream: bool,
    tune: i8,
    fine: i8,
    volume: u8,
    pan: i16,
    loop: [2]u16,
    slices: u8,
    audio: []const u8,

    pub fn extract(info: Info, a: Allocator) ![]u8 {
        if (info.channels == 0) return error.MissingAudio;
        return Wave.interleaved(a, info.audio, info.frames, info.channels);
    }
};

pub fn inspect(file: []const u8) !Info {
    if (file.len > Wave.limit) return error.FileTooLarge;
    if (file.len < 388 or !std.mem.eql(u8, file[0..4], "TI\x01\x00")) return error.ExpectedInstrument;
    if ((file[8] != 9 and file[8] != 8) or read(u16, file, 12) != instrument_len) return error.UnsupportedPtiLayout;
    for (file[9..12]) |v| if (v != file[8]) return error.BadPtiVersion;
    const meta = file[16..388];
    const frames: usize = read(u32, meta, 44);
    if (file.len > 388 and file.len < pcm_start) return error.BadPcmLength;
    const audio = file[@min(file.len, pcm_start)..];
    const channels: u8 = if (audio.len == 0) 0 else if (audio.len == @as(u64, frames) * 2) 1 else if (audio.len == @as(u64, frames) * 4) 2 else return error.BadPcmLength;
    const stored = if (file.len >= pcm_start) read(u32, file, 388) else 0;
    if (meta[360] > 48) return error.SliceCount;
    return .{
        .name = Name.from(std.mem.sliceTo(meta[5..37], 0)),
        .version = file[8],
        .frames = frames,
        .channels = channels,
        .crc = if (stored == 0) .absent else if (stored == std.hash.Crc32.hash(file[0..388])) .valid else .mismatch,
        .stream = meta[59] == 'S',
        .mode = std.enums.fromInt(Mode, meta[60]) orelse return error.UnsupportedMode,
        .tune = @bitCast(meta[254]),
        .fine = @bitCast(meta[255]),
        .volume = meta[256],
        .pan = read(i16, meta, 260),
        .loop = .{ read(u16, meta, 64), read(u16, meta, 66) },
        .slices = meta[360],
        .audio = audio,
    };
}
