//! RIFF WAVE interchange for Wave 16. The file contains one cycle per 2048
//! samples. Only the first channel is read. Never resample to the host rate.
const std = @import("std");
const Allocator = std.mem.Allocator;
pub const cycle = 2048;
pub const max_frames = 256;
const Format = struct { tag: u16, stride: usize, bits: u16 };
const metadata = "<!>2048 00000000";

fn read(comptime T: type, bytes: []const u8, pos: usize) T {
    return std.mem.readInt(T, bytes[pos..][0..(@bitSizeOf(T) / 8)], .little);
}

fn write(comptime T: type, bytes: []u8, pos: usize, v: T) void {
    std.mem.writeInt(T, bytes[pos..][0..(@bitSizeOf(T) / 8)], v, .little);
}

fn format(b: []const u8) !Format {
    if (b.len < 16) return error.InvalidWaveData;
    var tag = read(u16, b, 0);
    const channels: usize = read(u16, b, 2);
    const rate = read(u32, b, 4);
    const stride: usize = read(u16, b, 12);
    const bits = read(u16, b, 14);
    if (tag == 0xfffe) {
        if (b.len < 40) return error.InvalidWaveData;
        const extra = read(u16, b, 16);
        if (extra < 22 or extra > b.len - 18 or read(u16, b, 18) > bits) return error.InvalidWaveData;
        // Check the whole subtype GUID. Valid bits in integer containers are
        // left-aligned, so dividing by the full-scale container still works.
        if (!std.mem.eql(u8, b[26..40], &.{ 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 })) return error.UnsupportedFormat;
        tag = read(u16, b, 24);
    }
    const supported = (tag == 1 and (bits == 16 or bits == 24 or bits == 32)) or (tag == 3 and bits == 32);
    if (!supported) return error.UnsupportedFormat;
    if (channels == 0 or rate == 0 or stride != channels * (bits / 8)) return error.InvalidWaveData;
    return .{ .tag = tag, .stride = stride, .bits = bits };
}

fn checkLength(samples: usize) !void {
    if (samples == 0 or samples % cycle != 0) return error.WrongFrameLength;
    if (samples > cycle * max_frames) return error.TooManyFrames;
}

fn checked(x: f32) !f32 {
    // Float files can legitimately peak above 1. Leave ample headroom, but
    // keep bogus finite bit patterns out of the FFT and power calculations.
    if (!std.math.isFinite(x) or @abs(x) > 1.0e6) return error.InvalidSample;
    return x;
}

pub fn decode(a: Allocator, bytes: []const u8) ![]f32 {
    if (bytes.len < 12 or !std.mem.eql(u8, bytes[0..4], "RIFF") or !std.mem.eql(u8, bytes[8..12], "WAVE")) return error.InvalidRiffHeader;
    const size: usize = read(u32, bytes, 4);
    if (size < 4 or size > bytes.len - 8) return error.InvalidRiffHeader;
    var chunks = bytes[12 .. 8 + size];
    var fmt: ?Format = null;
    var data: ?[]const u8 = null;
    while (chunks.len != 0) {
        if (chunks.len < 8) return error.InvalidWaveData;
        const id = chunks[0..4];
        const n: usize = read(u32, chunks, 4);
        chunks = chunks[8..];
        if (n > chunks.len or n + (n & 1) > chunks.len) return error.InvalidWaveData;
        const payload = chunks[0..n];
        chunks = chunks[n + (n & 1) ..];
        if (std.mem.eql(u8, id, "fmt ")) {
            if (fmt != null) return error.InvalidWaveData;
            fmt = try format(payload);
        } else if (std.mem.eql(u8, id, "data")) {
            if (data != null) return error.InvalidWaveData;
            data = payload;
        } else if (std.mem.eql(u8, id, "clm ") and std.mem.startsWith(u8, payload, "<!>")) {
            // Don't silently reinterpret two shorter cycles as a single wave.
            var end: usize = 3;
            while (end < n and std.ascii.isDigit(payload[end])) end += 1;
            const length = std.fmt.parseInt(u32, payload[3..end], 10) catch return error.WrongFrameLength;
            if (length != cycle) return error.WrongFrameLength;
        }
    }
    const info = fmt orelse return error.InvalidWaveData;
    const raw = data orelse return error.InvalidWaveData;
    if (raw.len % info.stride != 0) return error.InvalidWaveData;
    const count = raw.len / info.stride;
    try checkLength(count);
    const out = try a.alloc(f32, count);
    errdefer a.free(out);
    for (out, 0..) |*v, i| {
        const pos = i * info.stride;
        v.* = if (info.tag == 3) try checked(@bitCast(read(u32, raw, pos))) else switch (info.bits) {
            16 => @as(f32, @floatFromInt(read(i16, raw, pos))) / 32768.0,
            24 => @as(f32, @floatFromInt(read(i24, raw, pos))) / 8388608.0,
            32 => @as(f32, @floatFromInt(read(i32, raw, pos))) / 2147483648.0,
            else => unreachable,
        };
    }
    return out;
}

pub fn encode(a: Allocator, samples: []const f32) ![]u8 {
    try checkLength(samples.len);
    const b = try a.alloc(u8, 82 + 4 * samples.len);
    errdefer a.free(b);
    @memcpy(b[0..4], "RIFF");
    write(u32, b, 4, @intCast(b.len - 8));
    @memcpy(b[8..16], "WAVEfmt ");
    write(u32, b, 16, 18);
    write(u16, b, 20, 3);
    write(u16, b, 22, 1);
    write(u32, b, 24, 48000);
    write(u32, b, 28, 48000 * 4);
    write(u16, b, 32, 4);
    write(u16, b, 34, 32);
    write(u16, b, 36, 0);
    @memcpy(b[38..42], "fact");
    write(u32, b, 42, 4);
    write(u32, b, 46, @intCast(samples.len));
    @memcpy(b[50..54], "clm ");
    write(u32, b, 54, metadata.len);
    @memcpy(b[58..74], metadata);
    @memcpy(b[74..78], "data");
    write(u32, b, 78, @intCast(4 * samples.len));
    for (samples, 0..) |s, i| write(u32, b, 82 + i * 4, @bitCast(try checked(s)));
    return b;
}

const t = std.testing;

test "Wave 16 WAV preserves all 256 cycles, including noninteger and quiet values" {
    const samples = try t.allocator.alloc(f32, max_frames * cycle);
    defer t.allocator.free(samples);
    for (samples, 0..) |*v, i| v.* = @as(f32, @floatFromInt(i)) / 350000.0 - 0.1;
    const wav = try encode(t.allocator, samples);
    defer t.allocator.free(wav);
    const loaded = try decode(t.allocator, wav);
    defer t.allocator.free(loaded);
    try t.expectEqualSlices(f32, samples, loaded);
}

test "Wave 16 WAV reads signed stereo PCM, skipping padded odd-length metadata" {
    inline for (.{ i16, i24, i32 }) |T| {
        const width = @bitSizeOf(T) / 8;
        const stride = width * 2;
        const b = try t.allocator.alloc(u8, 56 + stride * cycle);
        defer t.allocator.free(b);
        @memset(b, 0);
        @memcpy(b[0..4], "RIFF");
        write(u32, b, 4, @intCast(b.len - 8));
        @memcpy(b[8..16], "WAVEJUNK");
        write(u32, b, 16, 3);
        @memcpy(b[20..23], "abc");
        @memcpy(b[24..28], "fmt ");
        write(u32, b, 28, 16);
        write(u16, b, 32, 1);
        write(u16, b, 34, 2);
        write(u32, b, 36, 44100);
        write(u32, b, 40, 44100 * stride);
        write(u16, b, 44, stride);
        write(u16, b, 46, @bitSizeOf(T));
        @memcpy(b[48..52], "data");
        write(u32, b, 52, stride * cycle);
        write(T, b, 56, std.math.minInt(T));
        write(T, b, 56 + width, std.math.maxInt(T));
        write(T, b, 56 + stride, @divExact(std.math.minInt(T), 2));
        write(T, b, b.len - stride, @divExact(std.math.minInt(T), -4));
        const samples = try decode(t.allocator, b);
        defer t.allocator.free(samples);
        try t.expectEqual(@as(usize, cycle), samples.len);
        try t.expectEqual(@as(f32, -1), samples[0]);
        try t.expectEqual(@as(f32, -0.5), samples[1]);
        try t.expectEqual(@as(f32, 0.25), samples[cycle - 1]);
    }
}

test "Wave 16 WAV validates the extensible subtype GUID and alignment" {
    var b: [40]u8 = @splat(0);
    write(u16, &b, 0, 0xfffe);
    write(u16, &b, 2, 2);
    write(u32, &b, 4, 48000);
    write(u16, &b, 12, 8);
    write(u16, &b, 14, 32);
    write(u16, &b, 16, 22);
    write(u16, &b, 18, 32);
    @memcpy(b[24..40], &[_]u8{ 3, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 });
    try t.expectEqual(3, (try format(&b)).tag);
    b[39] ^= 1;
    try t.expectError(error.UnsupportedFormat, format(&b));
    b[39] ^= 1;
    b[12] = 2;
    try t.expectError(error.InvalidWaveData, format(&b));
}

test "Wave 16 WAV rejects partial cycles, bad chunks, wrong metadata and nonfinite floats" {
    const a = t.allocator;
    const samples: [cycle]f32 = @splat(0);
    try t.expectError(error.WrongFrameLength, encode(a, samples[0 .. cycle - 1]));
    try t.expectError(error.TooManyFrames, checkLength(cycle * (max_frames + 1)));
    const b = try encode(a, &samples);
    defer a.free(b);
    try t.expectError(error.InvalidRiffHeader, decode(a, b[0 .. b.len - 1]));
    write(u32, b, 78, 0xffffffff);
    try t.expectError(error.InvalidWaveData, decode(a, b));
    write(u32, b, 78, cycle * 4);
    @memcpy(b[61..65], "1024");
    try t.expectError(error.WrongFrameLength, decode(a, b));
    @memcpy(b[61..65], "2048");
    write(u32, b, b.len - 4, @bitCast(std.math.nan(f32)));
    try t.expectError(error.InvalidSample, decode(a, b));
}
