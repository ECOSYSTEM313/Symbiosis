// SPDX-License-Identifier: AGPL-3.0-or-later
//! Bounded little-endian RIFF parser and offline sample-rate conversion.
//! A truncated take is an error here. Do not quietly pack a partial recording.
const std = @import("std");
const Wave = @This();
pub const rate = 44100;
pub const limit = 256 * 1024 * 1024;
const Allocator = std.mem.Allocator;

sound: []const u8,
channels: u8,
hz: u32,
width: u8,
floating: bool,
frames: usize,
cue: ?[]const u8,

pub fn read(comptime T: type, data: []const u8, offset: usize) T {
    return std.mem.readInt(T, data[offset..][0..@sizeOf(T)], .little);
}
pub fn put(comptime T: type, data: []u8, offset: usize, x: T) void {
    std.mem.writeInt(T, data[offset..][0..@sizeOf(T)], x, .little);
}

pub fn parse(src: []const u8) !Wave {
    if (src.len < 12 or !std.mem.eql(u8, src[0..4], "RIFF") or !std.mem.eql(u8, src[8..12], "WAVE"))
        return error.ExpectedRiffWave;
    if (src.len > limit) return error.FileTooLarge;
    if (read(u32, src, 4) != src.len - 8) return error.BadRiffLength;
    var pos: usize = 12;
    var format: ?[]const u8 = null;
    var sound: ?[]const u8 = null;
    var cue: ?[]const u8 = null;
    while (pos < src.len) {
        if (src.len - pos < 8) return error.BadWaveChunk;
        const id = src[pos..][0..4];
        const n: usize = read(u32, src, pos + 4);
        pos += 8;
        if (n > src.len - pos) return error.BadWaveChunk;
        const body = src[pos..][0..n];
        if (std.mem.eql(u8, id, "fmt ")) {
            if (format != null) return error.DuplicateFormat;
            format = body;
        } else if (std.mem.eql(u8, id, "data")) {
            if (sound != null) return error.DuplicateAudio;
            sound = body;
        } else if (std.mem.eql(u8, id, "cue ")) {
            if (cue != null) return error.DuplicateCues;
            cue = body;
        }
        // Some recorders omit the last pad byte when there is no next chunk.
        pos += n;
        if (pos < src.len) pos += n & 1;
    }
    const fmt = format orelse return error.MissingFormat;
    const data = sound orelse return error.MissingAudio;
    if (fmt.len < 16) return error.BadWaveFormat;
    const ch = read(u16, fmt, 2);
    const hz = read(u32, fmt, 4);
    const bits = read(u16, fmt, 14);
    if (ch != 1 and ch != 2) return error.ExpectedMonoOrStereo;
    if (hz < 8000 or hz > 384000) return error.UnsupportedRate;
    var tag = read(u16, fmt, 0);
    if (tag == 0xfffe) {
        const guid = [_]u8{ 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 };
        if (fmt.len < 40 or read(u16, fmt, 16) < 22 or read(u16, fmt, 16) > fmt.len - 18 or
            !std.mem.eql(u8, fmt[26..40], &guid) or read(u16, fmt, 18) > bits) return error.BadWaveFormat;
        tag = read(u16, fmt, 24);
    }
    if (!(tag == 1 and (bits == 8 or bits == 16 or bits == 24 or bits == 32)) and
        !(tag == 3 and (bits == 32 or bits == 64))) return error.UnsupportedWaveEncoding;
    const stride = ch * (bits / 8);
    if (read(u16, fmt, 12) != stride or read(u32, fmt, 8) != hz * stride or data.len % stride != 0)
        return error.BadWaveAlignment;
    if (data.len == 0) return error.EmptyAudio;
    return .{
        .sound = data,
        .channels = @intCast(ch),
        .hz = hz,
        .width = @intCast(bits / 8),
        .floating = tag == 3,
        .frames = data.len / stride,
        .cue = cue,
    };
}

pub fn targetFrames(w: Wave) usize {
    const n = (@as(u64, w.frames) * rate + w.hz / 2) / w.hz;
    return @max(1, @as(usize, @intCast(n)));
}

fn sample(w: Wave, frame: usize, ch: usize) f64 {
    const b = w.sound[(frame * w.channels + ch) * w.width ..];
    if (w.floating) return if (w.width == 4) @as(f32, @bitCast(read(u32, b, 0))) else @bitCast(read(u64, b, 0));
    return switch (w.width) {
        1 => @as(f64, @floatFromInt(@as(i16, b[0]) - 128)) / 128,
        2 => @as(f64, @floatFromInt(read(i16, b, 0))) / 32768,
        3 => @as(f64, @floatFromInt(std.mem.readInt(i24, b[0..3], .little))) / 8388608,
        4 => @as(f64, @floatFromInt(read(i32, b, 0))) / 2147483648,
        else => unreachable,
    };
}

// A normalized Blackman-windowed sinc, widened for decimation. Phase positions
// come from the exact sample-rate ratio so the output length never drifts.
const Kernel = struct {
    taps: []f64,
    radius: usize,
    const phases = 512;

    fn init(a: Allocator, hz: u32) !Kernel {
        const ratio = @min(1, rate / @as(f64, @floatFromInt(hz)));
        const cutoff = ratio * 0.95;
        const radius: usize = @intFromFloat(@ceil(24 / ratio));
        const taps = try a.alloc(f64, (phases + 1) * radius * 2);
        const pi = std.math.pi;
        for (0..phases + 1) |i| {
            const phase = @as(f64, @floatFromInt(i)) / phases;
            const row = taps[i * radius * 2 ..][0 .. radius * 2];
            var total: f64 = 0;
            for (row, 0..) |*p, k| {
                const x = @as(f64, @floatFromInt(k + 1)) - @as(f64, @floatFromInt(radius)) - phase;
                const angle = x * pi / @as(f64, @floatFromInt(radius));
                const window = 0.42 + 0.5 * @cos(angle) + 0.08 * @cos(2 * angle);
                p.* = window * (if (@abs(x) < 1e-12) cutoff else @sin(pi * x * cutoff) / (pi * x));
                total += p.*;
            }
            for (row) |*p| p.* /= total;
        }
        return .{ .taps = taps, .radius = radius };
    }

    fn at(k: Kernel, w: Wave, out: usize, ch: usize) f64 {
        const position = @as(u64, out) * w.hz;
        const base: usize = @intCast(position / rate);
        const phase_pos = (position % rate) * phases;
        const phase: usize = @intCast(phase_pos / rate);
        const blend = @as(f64, @floatFromInt(phase_pos % rate)) / rate;
        const width = k.radius * 2;
        const row = k.taps[phase * width ..][0..width];
        const next = k.taps[(phase + 1) * width ..][0..width];
        var sum: f64 = 0;
        for (row, next, 0..) |left, right, i| {
            const index = @min(w.frames - 1, (base + i + 1) -| k.radius);
            sum += (left + (right - left) * blend) * w.sample(index, ch);
        }
        return sum;
    }
};

/// Each channel is contiguous. Same-rate 16-bit PCM is copied exactly. TPDF
/// dither only accompanies precision reduction, mixing or interpolation.
pub fn planar(w: Wave, a: Allocator, dst: []u8, mono: bool) !usize {
    const frames = w.targetFrames();
    const channels: u8 = if (mono) 1 else w.channels;
    if (dst.len != frames * channels * 2) return error.BadPcmLength;
    const kernel = if (w.hz != rate) try Kernel.init(a, w.hz) else null;
    defer if (kernel) |k| a.free(k.taps);
    const mix = channels != w.channels;
    const dither = kernel != null or w.width > 2 or mix;
    var prng = std.Random.DefaultPrng.init(0x86a77caa);
    const random = prng.random();
    var clipped: usize = 0;
    for (0..channels) |ch| for (0..frames) |i| {
        var value = if (kernel) |k| k.at(w, i, ch) else w.sample(i, ch);
        if (mix) {
            const right = if (kernel) |k| k.at(w, i, 1) else w.sample(i, 1);
            value = 0.5 * (value + right);
        }
        if (!std.math.isFinite(value)) return error.NonFiniteSample;
        if (value < -1 or value > 1) clipped += 1;
        const noise: f64 = if (dither and value != 0) random.float(f64) - random.float(f64) else 0;
        const pcm = std.math.clamp(@round(std.math.clamp(value, -1, 1) * 32768 + noise), -32768, 32767);
        put(i16, dst, 2 * (ch * frames + i), @intFromFloat(pcm));
    };
    return clipped;
}

pub fn interleaved(a: Allocator, audio: []const u8, frames: usize, channels: u8) ![]u8 {
    if (channels < 1 or channels > 2 or audio.len > limit or audio.len % (channels * 2) != 0 or
        audio.len / (channels * 2) != frames or frames == 0) return error.BadPcmLength;
    const file = try a.alloc(u8, audio.len + 44);
    @memcpy(file[0..4], "RIFF");
    put(u32, file, 4, @intCast(file.len - 8));
    @memcpy(file[8..16], "WAVEfmt ");
    put(u32, file, 16, 16);
    put(u16, file, 20, 1);
    put(u16, file, 22, channels);
    put(u32, file, 24, rate);
    put(u32, file, 28, @as(u32, channels) * rate * 2);
    put(u16, file, 32, channels * 2);
    put(u16, file, 34, 16);
    @memcpy(file[36..40], "data");
    put(u32, file, 40, @intCast(audio.len));
    for (0..channels) |ch| for (0..frames) |i| {
        const at = 2 * (ch * frames + i);
        const to = 44 + 2 * (i * channels + ch);
        file[to..][0..2].* = audio[at..][0..2].*;
    };
    return file;
}
