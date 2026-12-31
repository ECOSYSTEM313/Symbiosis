const std = @import("std");
const Reader = @import("reader.zig");
const Sound = @import("sound.zig");

/// Short files made for these tests, and the frames that the decoder of macOS gives for each.
const files = [_]struct { name: []const u8, frames: usize, wide: u32, rate: f64, file: []const u8 }{
    // LAME's tag says what to cut at both ends.
    .{ .name = "tagged.mp3", .frames = 8820, .wide = 2, .rate = 44100, .file = @embedFile("assets/mp3/tagged.mp3") },
    // No tag: only what the filters lag behind goes.
    .{ .name = "bare.mp3", .frames = 10368, .wide = 2, .rate = 44100, .file = @embedFile("assets/mp3/bare.mp3") },
    // MPEG-2 with one channel and a changing bit rate.
    .{ .name = "mono.mp3", .frames = 4410, .wide = 1, .rate = 22050, .file = @embedFile("assets/mp3/mono.mp3") },
    // The end of a longer file. Its first frame borrows from one that is gone.
    .{ .name = "cut.mp3", .frames = 14976, .wide = 2, .rate = 44100, .file = @embedFile("assets/mp3/cut.mp3") },
    // Frames with a checksum, which the decoder library does not find the tag behind.
    .{ .name = "protected.mp3", .frames = 8820, .wide = 2, .rate = 44100, .file = @embedFile("assets/mp3/protected.mp3") },
    // A tag whose own checksum is wrong, as ffmpeg writes it for one channel. It is not believed.
    .{ .name = "wrong-crc.mp3", .frames = 10368, .wide = 1, .rate = 44100, .file = @embedFile("assets/mp3/wrong-crc.mp3") },
    // Louder than full scale.
    .{ .name = "loud.mp3", .frames = 8820, .wide = 2, .rate = 44100, .file = @embedFile("assets/mp3/loud.mp3") },
};

fn count(r: Reader) !struct { frames: usize, peak: f32 } {
    var part: [1500]f32 = undefined;
    var n: usize = 0;
    var peak: f32 = 0;
    while (true) {
        const got = try r.next(&part);
        if (got.len == 0) return .{ .frames = n / r.wide, .peak = peak };
        n += got.len;
        for (got) |x| peak = @max(peak, @abs(x));
    }
}

/// A file with the note that iTunes leaves: 528 frames before the sound and 4000 of it.
fn noted(alloc: std.mem.Allocator, sound: []const u8) ![]u8 {
    const said = "\x00engiTunSMPB\x00 00000000 00000210 0000099B 0000000000000FA0";
    const n = 10 + said.len;
    const out = try alloc.alloc(u8, 10 + n + sound.len);
    out[0..10].* = "ID3\x03\x00\x00\x00\x00\x00\x00".*;
    out[9] = @intCast(n);
    out[10..14].* = "COMM".*;
    std.mem.writeInt(u32, out[14..18], said.len, .big);
    out[18..20].* = .{ 0, 0 };
    @memcpy(out[20..][0..said.len], said);
    @memcpy(out[20 + said.len ..], sound);
    return out;
}

test "MP3 files have the length that the decoder of macOS gives them" {
    const alloc = std.testing.allocator;
    for (files) |f| {
        errdefer std.debug.print("{s}\n", .{f.name});
        try std.testing.expectEqual(.mp3, Reader.kindOf(f.file).?);
        const r = try Reader.from(alloc, try alloc.dupe(u8, f.file));
        defer r.close();
        try std.testing.expectEqual(f.rate, r.rate);
        try std.testing.expectEqual(f.wide, r.wide);
        const got = try count(r);
        try std.testing.expectEqual(f.frames, got.frames);
        try std.testing.expect(got.peak > 0.2 and got.peak <= 1);
    }
    const r = try Reader.from(alloc, try noted(alloc, files[1].file));
    defer r.close();
    try std.testing.expectEqual(4000, (try count(r)).frames);
}

test "MP3 files sound the same through our reader as through that of the system" {
    if (@import("builtin").os.tag != .macos) return error.SkipZigTest;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const note = try noted(alloc, files[1].file);
    defer alloc.free(note);
    for (0..files.len + 1) |i| {
        const name = if (i < files.len) files[i].name else "noted.mp3";
        errdefer std.debug.print("{s}\n", .{name});
        try tmp.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = if (i < files.len) files[i].file else note });
        const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/{s}", .{ tmp.sub_path, name });
        defer alloc.free(path);
        const verdict = try Sound.compare(path);
        errdefer std.debug.print("{any}\n", .{verdict});
        try std.testing.expect(verdict == .same);
    }
}

test "a damaged MP3 file ends or goes on, and does nothing worse" {
    const alloc = std.testing.allocator;
    var prng = std.Random.DefaultPrng.init(11);
    const r = prng.random();
    for (0..600) |i| {
        const whole = files[i % files.len].file;
        const bytes = try alloc.dupe(u8, whole[0..if (i % 3 == 0) r.uintLessThan(usize, whole.len) else whole.len]);
        if (bytes.len > 0) for (0..1 + r.uintLessThan(usize, 40)) |_| {
            bytes[r.uintLessThan(usize, bytes.len)] = r.int(u8);
        };
        const reader = Reader.from(alloc, bytes) catch continue;
        defer reader.close();
        const got = count(reader) catch continue;
        try std.testing.expect(got.peak <= 1);
    }
}
