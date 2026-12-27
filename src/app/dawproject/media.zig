//! DAWproject media. Archive paths never become local paths. The app owns a
//! durable copy of each distinct waveform so a saved song can reopen by itself.
const std = @import("std");
const Files = @import("../sound.zig");
const Writer = @import("../writer.zig");
const Sound = @import("../../rack/recording.zig");
const Dir = std.Io.Dir;
const Allocator = std.mem.Allocator;

extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;

pub fn library(_: std.Io, alloc: Allocator) ![]const u8 {
    const home = std.mem.span(getenv("HOME") orelse return error.NoHome);
    if (!std.fs.path.isAbsolute(home)) return error.NoHome;
    return std.fs.path.join(alloc, &.{ home, "Music", "Symbiosis", "Imports" });
}

/// Both macOS targets store the engine's stereo floats in WAV byte order.
/// The two slices let imports write directly from decoded audio.
fn parts(sound: *const Sound, header: *[94]u8) ![2][]const u8 {
    comptime std.debug.assert(@sizeOf(@Vector(2, f32)) == 8 and @import("builtin").cpu.arch.endian() == .little);
    if (sound.frames.len < 8 or !(sound.rate >= Sound.slowest and sound.rate <= Sound.fastest)) return error.NotASound;
    const rate: u32 = @intFromFloat(@round(sound.rate));
    if (sound.frames.len > @as(usize, rate) * Sound.seconds) return error.TooLong;
    return .{ Writer.header(header, rate, 32, sound.frames.len, 0, false), std.mem.sliceAsBytes(sound.frames) };
}

pub fn wav(alloc: Allocator, sound: *const Sound) ![]const u8 {
    var header: [94]u8 = undefined;
    const data = try parts(sound, &header);
    return std.mem.concat(alloc, u8, &data);
}

fn extension(data: []const u8) ?[]const u8 {
    if (data.len < 12) return null;
    if (std.mem.eql(u8, data[8..12], "WAVE")) {
        if (std.mem.eql(u8, data[0..4], "RF64")) return "wav";
        if (std.mem.eql(u8, data[0..4], "RIFF") and std.mem.readInt(u32, data[4..8], .little) <= data.len - 8) return "wav";
    }
    if (std.mem.eql(u8, data[0..4], "FORM") and
        (std.mem.eql(u8, data[8..12], "AIFF") or std.mem.eql(u8, data[8..12], "AIFC")) and
        std.mem.readInt(u32, data[4..8], .big) <= data.len - 8) return "aif";
    if (std.mem.eql(u8, data[0..4], "fLaC")) return "flac";
    if (std.mem.eql(u8, data[0..4], "caff")) return "caf";
    return null;
}

pub fn supports(data: []const u8) bool {
    return extension(data) != null;
}

/// Core Audio requires a pathname. Stage the input exclusively, then remove
/// it whether the decoder accepts it or not. Never use the archive's filename.
fn decode(io: std.Io, alloc: Allocator, dir: Dir, folder: []const u8, data: []const u8, ext: []const u8) !*Sound {
    var nonce: [16]u8 = undefined;
    io.random(&nonce);
    var buf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&buf, ".import-{x}.{s}", .{ &nonce, ext });
    const path = try std.fs.path.join(alloc, &.{ folder, name });
    defer alloc.free(path);
    const file = try dir.createFile(io, name, .{ .exclusive = true });
    defer dir.deleteFile(io, name) catch {};
    {
        defer file.close(io);
        try file.writeStreamingAll(io, data);
    }
    // Read past the ordinary limit so a long asset cannot silently lose its tail.
    return Files.begin(alloc, path, Sound.seconds + 1);
}

fn matches(io: std.Io, dir: Dir, name: []const u8, data: [2][]const u8) !bool {
    const stat = try dir.statFile(io, name, .{ .follow_symlinks = false });
    if (stat.kind != .file or stat.size != data[0].len + data[1].len) return false;
    const file = try dir.openFile(io, name, .{ .follow_symlinks = false });
    defer file.close(io);
    var buf: [64 * 1024]u8 = undefined;
    var offset: usize = 0;
    for (data) |bytes| {
        var left = bytes;
        while (left.len > 0) {
            const n = @min(buf.len, left.len);
            if (try file.readPositionalAll(io, buf[0..n], offset) != n or !std.mem.eql(u8, buf[0..n], left[0..n])) return false;
            offset += n;
            left = left[n..];
        }
    }
    return true;
}

pub fn load(io: std.Io, alloc: Allocator, folder: []const u8, data: []const u8) !*Sound {
    const ext = extension(data) orelse return error.NotASound;
    const dir = try Dir.cwd().createDirPathOpen(io, folder, .{ .open_options = .{ .follow_symlinks = false } });
    defer dir.close(io);
    var path_buf: [Dir.max_path_bytes]u8 = undefined;
    const absolute = path_buf[0..try dir.realPath(io, &path_buf)];
    const sound = try decode(io, alloc, dir, absolute, data, ext);
    errdefer sound.release();
    var header: [94]u8 = undefined;
    const content = try parts(sound, &header);
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    for (content) |bytes| hash.update(bytes);
    const key = hash.finalResult();

    // A musician might have edited an earlier import. Reuse byte-identical
    // copies only, and publish new audio with an atomic no-replace operation.
    var buf: [96]u8 = undefined;
    for (0..32) |i| {
        const name = if (i == 0) try std.fmt.bufPrint(&buf, "Audio-{x}.wav", .{&key}) else try std.fmt.bufPrint(&buf, "Audio-{x}-{d}.wav", .{ &key, i });
        const found = matches(io, dir, name, content) catch |err| switch (err) {
            error.FileNotFound => null,
            else => return err,
        };
        if (found == false) continue;
        const path = try std.fs.path.join(alloc, &.{ absolute, name });
        errdefer alloc.free(path);
        if (found == null) {
            var output = try dir.createFileAtomic(io, name, .{});
            defer output.deinit(io);
            for (content) |bytes| try output.file.writeStreamingAll(io, bytes);
            try output.file.sync(io);
            output.link(io) catch |err| switch (err) {
                error.PathAlreadyExists => {
                    alloc.free(path);
                    continue;
                },
                else => return err,
            };
        }
        alloc.free(sound.path);
        sound.path = path;
        sound.name = .from(std.fs.path.stem(name));
        return sound;
    }
    return error.PathAlreadyExists;
}

const testing = std.testing;
test "DAWproject media preserves stereo float samples, reuses identical files and never overwrites an edit" {
    const io = testing.io;
    const a = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/Imported audio", .{tmp.sub_path});
    defer a.free(home);
    const frames = try a.alloc(@Vector(2, f32), 1024);
    for (frames, 0..) |*frame, i| {
        const sample = @as(f32, @floatFromInt(i)) / 512;
        frame.* = .{ sample, -sample * 0.75 };
    }
    const source = try Sound.init(a, "Source", 44100, frames);
    defer source.release();
    const data = try wav(a, source);
    defer a.free(data);
    try testing.expect(supports(data));
    const copy = try load(io, a, home, data);
    defer copy.release();
    try testing.expect(std.fs.path.isAbsolute(copy.path));
    try testing.expectEqual(44100, copy.rate);
    try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(frames), std.mem.sliceAsBytes(copy.frames));
    const again = try load(io, a, home, data);
    defer again.release();
    try testing.expectEqualStrings(copy.path, again.path);
    const reopened = try Files.open(a, copy.path);
    defer reopened.release();
    try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(frames), std.mem.sliceAsBytes(reopened.frames));

    const changed = try a.dupe(u8, data);
    defer a.free(changed);
    changed[changed.len - 2] ^= 1;
    try Dir.cwd().writeFile(io, .{ .sub_path = copy.path, .data = changed });
    const other = try load(io, a, home, data);
    defer other.release();
    try testing.expect(!std.mem.eql(u8, copy.path, other.path));
    const original = try Dir.cwd().readFileAlloc(io, copy.path, a, .limited(data.len + 1));
    defer a.free(original);
    try testing.expectEqualSlices(u8, changed, original);
}

test "DAWproject media accepts PCM WAV and AIFF, rejects unsupported or truncated inputs, and removes staging files" {
    const io = testing.io;
    const a = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var path: [Dir.max_path_bytes]u8 = undefined;
    const home = path[0..try tmp.dir.realPath(io, &path)];
    var pcm: [44 + 4096]u8 = undefined;
    Files.wav(&pcm, 48000, 1024);
    for ([_][]const u8{ "", "invalid external file path", pcm[0..32], pcm[0 .. pcm.len - 4], "fLaCbroken input" }) |bad|
        try testing.expectError(error.NotASound, load(io, a, home, bad));
    var iter = tmp.dir.iterate();
    try testing.expectEqual(null, try iter.next(io));
    const sound = try load(io, a, home, &pcm);
    defer sound.release();
    try testing.expectEqual(48000, sound.rate);
    try testing.expectEqual(1024, sound.frames.len);
    const input = try std.fs.path.join(a, &.{ home, "source.aiff" });
    defer a.free(input);
    const writer = try Writer.create(io, a, input, .{ .format = .aiff, .bits = 32, .rate = 48000, .frames = sound.frames.len });
    writer.put(sound.frames) catch |err| {
        writer.abandon();
        return err;
    };
    try writer.finish();
    const aiff = try tmp.dir.readFileAlloc(io, "source.aiff", a, .limited(16384));
    defer a.free(aiff);
    const second = try load(io, a, home, aiff);
    defer second.release();
    try testing.expectEqualStrings(sound.path, second.path);
}
