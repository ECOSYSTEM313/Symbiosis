// SPDX-License-Identifier: AGPL-3.0-or-later
const std = @import("std");
const t = std.testing;
const pti = @import("pti.zig");
const Wave = pti.Wave;
const alloc = t.allocator;
const put = Wave.put;
const read = Wave.read;

test "PTI version 9 uses ARM offsets, metadata CRC and exact stereo planes" {
    const pcm = [_]u8{ 0, 0x80, 0xff, 0x7f, 5, 0, 23, 0 };
    const wav = try Wave.interleaved(alloc, &pcm, 2, 2);
    defer alloc.free(wav);
    const made = try pti.pack(alloc, wav, .from(" Test/:? voice. "), .{ .tune = -5, .fine = -17, .pan = 73, .stream = true });
    const b = made.file;
    defer alloc.free(b);
    try t.expectEqual(0, made.clipped);
    try t.expectEqualStrings("TI\x01\x00\x01\x02\x00\x01\x09\x09\x09\x09\x74\x01\x00\x00", b[0..16]);
    try t.expectEqualStrings("Test___ voice", std.mem.sliceTo(b[21..53], 0));
    try t.expectEqual(0, read(u32, b, 56));
    try t.expectEqual(2, read(u32, b, 60));
    try t.expectEqual(2048, read(u16, b, 64));
    try t.expectEqual('S', b[75]);
    try t.expectEqual(65534, read(u16, b, 82));
    try t.expectEqual(10, read(u16, b, 98));
    try t.expectEqual(1, b[111]);
    try t.expectEqual(2, b[212]);
    try t.expectEqual(16, b[386]);
    try t.expectEqualSlices(u8, &pcm, b[392..]);
    const info = try pti.inspect(b);
    try t.expectEqual(@as(i8, -5), info.tune);
    try t.expectEqual(@as(i8, -17), info.fine);
    try t.expectEqual(73, info.pan);
    try t.expect(info.crc == .valid and info.stream);
    const extracted = try info.extract(alloc);
    defer alloc.free(extracted);
    try t.expectEqualSlices(u8, wav, extracted);
    b[392] ^= 1;
    try t.expect((try pti.inspect(b)).crc == .valid);
    b[21] ^= 1;
    try t.expect((try pti.inspect(b)).crc == .mismatch);
    put(u32, b, 388, 0);
    try t.expect((try pti.inspect(b)).crc == .absent);
    @memset(b[8..12], 8);
    try t.expectEqual(8, (try pti.inspect(b)).version);
}

test "Legacy metadata is reported separately and lengths never silently truncate data" {
    const wav = try Wave.interleaved(alloc, &@as([64]u8, @splat(0)), 32, 1);
    defer alloc.free(wav);
    const made = try pti.pack(alloc, wav, .from("Tone"), .{});
    defer alloc.free(made.file);
    const b = made.file;
    for (0..b.len) |n| {
        if (pti.inspect(b[0..n])) |info| {
            try t.expect(n == 388 or n == 392);
            try t.expectEqual(0, info.channels);
            try t.expectError(error.MissingAudio, info.extract(alloc));
        } else |_| {}
    }
    for (0..392) |k| {
        const old = b[k];
        for ([_]u8{ 0, 1, 8, 9, 47, 49, 255 }) |v| {
            b[k] = v;
            if (pti.inspect(b)) |info| {
                _ = info.name.text();
                try t.expect(info.channels <= 2 and info.slices <= 48);
            } else |_| {}
        }
        b[k] = old;
    }
    b[10] = 7;
    try t.expectError(error.BadPtiVersion, pti.inspect(b));
    b[10] = 9;
    put(u32, b, 60, 0xffffffff);
    try t.expectError(error.BadPcmLength, pti.inspect(b));
}

test "Loop boundaries and slice markers follow source frames at other rates" {
    const wav = try Wave.interleaved(alloc, &@as([960]u8, @splat(0)), 480, 1);
    defer alloc.free(wav);
    put(u32, wav, 24, 48000);
    put(u32, wav, 28, 96000);
    const result = try pti.pack(alloc, wav, .from("Loop"), .{ .mode = .pingpong, .loop = .{ 120, 360 } });
    defer alloc.free(result.file);
    const info = try pti.inspect(result.file);
    try t.expectEqual(441, info.frames);
    try t.expectEqual([2]u16{ 16384, 49151 }, info.loop);
    try t.expectEqual(pti.Mode.pingpong, info.mode);
    const slices = try pti.pack(alloc, wav, .from("Hits"), .{ .mode = .beat, .slices = 48 });
    defer alloc.free(slices.file);
    try t.expectEqual(48, (try pti.inspect(slices.file)).slices);
    try t.expectEqual(32768, read(u16, slices.file, 280 + 24 * 2));
    try t.expectError(error.InvalidLoopFrames, pti.pack(alloc, wav, .from("Bad"), .{ .mode = .forward, .loop = .{ 480, 481 } }));
    try t.expectError(error.SliceCount, pti.pack(alloc, wav, .from("Bad"), .{ .mode = .beat, .slices = 49 }));
    try t.expectError(error.InstrumentRange, pti.pack(alloc, wav, .from("Bad"), .{ .tune = -25 }));
}

test "Unsorted WAV cues become sorted slice starts with zero inserted" {
    const wav = try Wave.interleaved(alloc, &@as([64]u8, @splat(0)), 32, 1);
    defer alloc.free(wav);
    var raw: [44 + 64 + 12 + 48]u8 = @splat(0);
    @memcpy(raw[0..wav.len], wav);
    put(u32, &raw, 4, raw.len - 8);
    const cue = raw[wav.len..];
    @memcpy(cue[0..4], "cue ");
    put(u32, cue, 4, 52);
    put(u32, cue, 8, 2);
    for ([_]u32{ 24, 8 }, 0..) |frame, i| {
        const entry = cue[12 + i * 24 ..];
        @memcpy(entry[8..12], "data");
        put(u32, entry, 20, frame);
    }
    const settings = pti.Settings{ .mode = .slice, .use_cues = true };
    const result = try pti.pack(alloc, &raw, .from("Kit"), settings);
    defer alloc.free(result.file);
    const info = try pti.inspect(result.file);
    try t.expectEqual(3, info.slices);
    for ([_]u16{ 0, 16384, 49151 }, 0..) |v, i| try t.expectEqual(v, read(u16, result.file, 280 + 2 * i));
    put(u32, cue, 32, 8);
    try t.expectError(error.SlicesTooClose, pti.pack(alloc, &raw, .from("Bad"), settings));
    put(u32, cue, 32, 32);
    try t.expectError(error.InvalidCueFrame, pti.pack(alloc, &raw, .from("Bad"), settings));
}

test "PCM widths, float export and partial RIFF chunks" {
    const wav = try Wave.interleaved(alloc, &.{ 0, 0, 0, 0, 0, 0, 0, 0 }, 4, 1);
    defer alloc.free(wav);
    for (0..wav.len) |n| try t.expectError(if (n < 12) error.ExpectedRiffWave else error.BadRiffLength, Wave.parse(wav[0..n]));
    put(u16, wav, 20, 3);
    put(u16, wav, 32, 4);
    put(u16, wav, 34, 32);
    put(u32, wav, 28, 4 * Wave.rate);
    put(u32, wav, 44, @bitCast(@as(f32, -0.5)));
    put(u32, wav, 48, @bitCast(@as(f32, 1.1)));
    const result = try pti.pack(alloc, wav, .from("Gain"), .{});
    defer alloc.free(result.file);
    try t.expectEqual(1, result.clipped);
    try t.expect(@abs(@as(i32, read(i16, result.file, 392)) + 16384) <= 1);
    put(u32, wav, 44, @bitCast(std.math.nan(f32)));
    try t.expectError(error.NonFiniteSample, pti.pack(alloc, wav, .from("Invalid"), .{}));
    put(u32, wav, 40, 0xffffffff);
    try t.expectError(error.BadWaveChunk, Wave.parse(wav));
}

test "Downsampling suppresses frequencies above the new Nyquist limit" {
    const frames = 4800;
    const wav = try Wave.interleaved(alloc, &@as([2 * frames]u8, @splat(0)), frames, 1);
    defer alloc.free(wav);
    put(u32, wav, 24, 96000);
    put(u32, wav, 28, 192000);
    for ([_]f64{ 1000, 30000 }) |freq| {
        for (0..frames) |i| {
            const phase = 2 * std.math.pi * freq * @as(f64, @floatFromInt(i)) / 96000;
            put(i16, wav, 44 + i * 2, @intFromFloat(14000 * @sin(phase)));
        }
        const made = try pti.pack(alloc, wav, .from("Probe"), .{});
        defer alloc.free(made.file);
        const info = try pti.inspect(made.file);
        try t.expectEqual(2205, info.frames);
        var peak: u16 = 0;
        for (100..info.frames - 100) |i| peak = @max(peak, @abs(read(i16, info.audio, 2 * i)));
        if (freq < 2000) try t.expect(peak > 13990) else try t.expect(peak < 10);
    }
}

test "Extensible stereo PCM becomes an exact silent mono sum when channels cancel" {
    const wav = try Wave.interleaved(alloc, &.{ 65, 0, 66, 0, 191, 255, 190, 255 }, 2, 2);
    defer alloc.free(wav);
    var b: [76]u8 = @splat(0);
    @memcpy(b[0..36], wav[0..36]);
    put(u32, &b, 4, b.len - 8);
    put(u32, &b, 16, 40);
    put(u16, &b, 20, 0xfffe);
    put(u16, &b, 36, 22);
    put(u16, &b, 38, 16);
    put(u32, &b, 40, 3);
    b[44..60].* = .{ 1, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 };
    @memcpy(b[60..], wav[36..]);
    const result = try pti.pack(alloc, &b, .from("Mono"), .{ .mono = true });
    defer alloc.free(result.file);
    const info = try pti.inspect(result.file);
    try t.expectEqual(1, info.channels);
    try t.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, info.audio);
    b[59] = 0xff;
    try t.expectError(error.BadWaveFormat, Wave.parse(&b));
}
