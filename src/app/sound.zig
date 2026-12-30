//! Reads sound files for the sampler and the audio tracks. On the Mac the system's own
//! decoders do that: WAV, AIFF, FLAC, MP3, AAC and the like. Elsewhere readers of our own
//! do it, for WAV, AIFF and FLAC. Main thread only.
const std = @import("std");
const Recording = @import("../rack/recording.zig");
const Own = @import("drums").Wolf16.Own;
const Squeezed = @import("drums").Wolf16.Squeezed;
const Wave = @import("wave.zig");
const Aiff = @import("aiff.zig");
const Flac = @import("flac.zig");

const Ref = *anyopaque;
const Format = extern struct { rate: f64, id: u32, flags: u32, packet_bytes: u32, packet_frames: u32, frame_bytes: u32, channels: u32, bits: u32, reserved: u32 = 0 };
const Buffer = extern struct { channels: u32, bytes: u32, data: [*]f32 };
const Buffers = extern struct { count: u32 = 1, one: Buffer };
extern fn CFURLCreateFromFileSystemRepresentation(alloc: ?Ref, path: [*]const u8, n: isize, folder: u8) ?Ref;
extern fn CFRelease(r: Ref) void;
extern fn ExtAudioFileOpenURL(url: Ref, out: *?Ref) i32;
extern fn ExtAudioFileDispose(f: Ref) i32;
extern fn ExtAudioFileGetProperty(f: Ref, id: u32, size: *u32, data: *anyopaque) i32;
extern fn ExtAudioFileSetProperty(f: Ref, id: u32, size: u32, data: *const anyopaque) i32;
extern fn ExtAudioFileRead(f: Ref, frames: *u32, out: *Buffers) i32;
fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}

/// What `File` can read, by the ends of the names.
pub const kinds = [_][]const u8{ "wav", "aif", "aiff", "aifc", "caf", "flac", "mp3", "m4a", "aac", "mp4", "au", "snd", "w64", "rf64", "ogg", "opus" };
pub fn isSound(path: []const u8) bool {
    const end = std.fs.path.extension(path);
    if (end.len < 2) return false;
    for (kinds) |k| if (std.ascii.eqlIgnoreCase(end[1..], k)) return true;
    return std.ascii.eqlIgnoreCase(end, ".brr");
}
/// An open file, which gives floats, one frame after the other.
const File = if (@import("builtin").os.tag == .macos) Apple else Plain;
const Plain = struct {
    bytes: []u8,
    how: *How,
    rate: f64,
    wide: u32,
    const How = union(enum) { wave: Wave, flac: Flac };
    const alloc = std.heap.smp_allocator;
    fn open(path: []const u8) !Plain {
        const io = std.Io.Threaded.global_single_threaded.io();
        const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .unlimited) catch return error.NotASound;
        errdefer alloc.free(bytes);
        const how = alloc.create(How) catch return error.NotASound;
        errdefer alloc.destroy(how);
        // By what the file begins with. The end of its name may be wrong.
        const begins = struct {
            fn f(b: []const u8, with: []const u8) bool {
                return std.mem.startsWith(u8, b, with);
            }
        }.f;
        if (begins(bytes, "FORM")) {
            how.* = .{ .wave = try Aiff.from(bytes) };
        } else if (begins(bytes, "fLaC") or begins(bytes, "ID3")) {
            how.* = .{ .flac = Flac.init(alloc, bytes) catch return error.NotASound };
        } else how.* = .{ .wave = try Wave.from(bytes) };
        return switch (how.*) {
            .wave => |w| .{ .bytes = bytes, .how = how, .rate = w.rate, .wide = w.wide },
            .flac => |x| .{ .bytes = bytes, .how = how, .rate = x.rate, .wide = x.wide },
        };
    }
    fn close(f: Plain) void {
        if (f.how.* == .flac) f.how.flac.deinit();
        alloc.destroy(f.how);
        alloc.free(f.bytes);
    }
    fn next(f: Plain, part: []f32) ![]const f32 {
        return switch (f.how.*) {
            .wave => |*w| w.next(part),
            .flac => |*x| x.next(part),
        };
    }
};
const Apple = struct {
    ref: Ref,
    rate: f64,
    wide: u32,
    fn open(path: []const u8) !Apple {
        const url = CFURLCreateFromFileSystemRepresentation(null, path.ptr, @intCast(path.len), 0) orelse return error.NotASound;
        defer CFRelease(url);
        var opened: ?Ref = null;
        if (ExtAudioFileOpenURL(url, &opened) != 0) return error.NotASound;
        const file = opened orelse return error.NotASound;
        errdefer _ = ExtAudioFileDispose(file);
        var f: Format = undefined;
        var size: u32 = @sizeOf(Format);
        if (ExtAudioFileGetProperty(file, code("ffmt"), &size, &f) != 0) return error.NotASound;
        if (!std.math.isFinite(f.rate) or f.channels == 0 or f.channels > 32) return error.NotASound;
        const wide = f.channels;
        f = .{ .rate = f.rate, .id = code("lpcm"), .flags = 1 | 8, .packet_bytes = 4 * wide, .packet_frames = 1, .frame_bytes = 4 * wide, .channels = wide, .bits = 32 };
        if (ExtAudioFileSetProperty(file, code("cfmt"), @sizeOf(Format), &f) != 0) return error.NotASound;
        return .{ .ref = file, .rate = f.rate, .wide = wide };
    }
    fn close(f: Apple) void {
        _ = ExtAudioFileDispose(f.ref);
    }
    /// The next few frames, or none at the end.
    fn next(f: Apple, part: []f32) ![]const f32 {
        var frames: u32 = @as(u32, @intCast(part.len)) / f.wide;
        var out = Buffers{ .one = .{ .channels = f.wide, .bytes = frames * 4 * f.wide, .data = part.ptr } };
        if (ExtAudioFileRead(f.ref, &frames, &out) != 0) return error.NotASound;
        for (part[0 .. frames * f.wide]) |*x| if (!std.math.isFinite(x.*)) {
            x.* = 0;
        };
        return part[0 .. frames * f.wide];
    }
};

/// Whether an audio track can take this file, without reading all of it.
pub fn readable(path: []const u8) bool {
    const file = File.open(path) catch return false;
    defer file.close();
    return file.rate >= Recording.slowest and file.rate <= Recording.fastest;
}
/// The whole sound for an audio track, with its first two channels.
pub fn open(alloc: std.mem.Allocator, path: []const u8) !*Recording {
    return begin(alloc, path, Recording.seconds);
}
/// Its first seconds.
pub fn begin(alloc: std.mem.Allocator, path: []const u8, seconds: f64) !*Recording {
    const file = try File.open(path);
    defer file.close();
    if (!(file.rate >= Recording.slowest and file.rate <= Recording.fastest)) return error.NotASound;
    const most: usize = @intFromFloat(file.rate * seconds);
    var frames: std.ArrayList(@Vector(2, f32)) = .empty;
    errdefer frames.deinit(alloc);
    var part: [16384]f32 = undefined;
    while (frames.items.len < most) {
        const got = try file.next(&part);
        if (got.len == 0) break;
        try frames.ensureUnusedCapacity(alloc, got.len / file.wide);
        var i: usize = 0;
        while (i < got.len) : (i += file.wide) frames.appendAssumeCapacity(.{ got[i], got[if (file.wide > 1) i + 1 else i] });
    }
    if (frames.items.len < 8) return error.NotASound;
    return .init(alloc, path, @floatCast(file.rate), try frames.toOwnedSlice(alloc));
}

pub const Loaded = struct { own: *Own, cut: bool };
/// The sound of a file for a sampler, with its first two channels, and whether its end was
/// left out because it is too long.
pub fn read(io: std.Io, alloc: std.mem.Allocator, path: []const u8) !Loaded {
    const title = std.fs.path.stem(path);
    if (std.ascii.eqlIgnoreCase(std.fs.path.extension(path), ".brr")) {
        const most = Squeezed.size(Own.longest);
        const file = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(16 * 1024 * 1024)) catch |e| return if (e == error.OutOfMemory) e else error.NotASound;
        defer alloc.free(file);
        // Some begin with the place of their loop.
        const all = file[if (file.len % Squeezed.block == 2) 2 else 0..];
        var n: usize = 0;
        while (n + Squeezed.block <= @min(all.len, most)) {
            n += Squeezed.block;
            // The last block says so.
            if (all[n - Squeezed.block] & 1 != 0) break;
        }
        return .{ .own = try Own.restore(alloc, title, 32000, n / Squeezed.block * 16, all[0..n]), .cut = n == most and all.len > most };
    }
    const file = try File.open(path);
    defer file.close();
    if (!(file.rate >= Own.slowest and file.rate <= Own.fastest)) return error.NotASound;
    const rate: u32 = @intFromFloat(@round(file.rate));
    const most = @min(Own.longest, @as(usize, rate) * Own.seconds);
    var sound: [2]std.ArrayList(f32) = @splat(.empty);
    defer for (&sound) |*x| x.deinit(alloc);
    const sides = sound[0..@min(2, file.wide)];
    var part: [8192]f32 = undefined;
    // One frame more than fits tells whether there is more.
    while (sound[0].items.len <= most) {
        const got = try file.next(&part);
        if (got.len == 0) break;
        var i: usize = 0;
        while (i < got.len) : (i += file.wide) for (sides, 0..) |*side, k| try side.append(alloc, got[i + k]);
    }
    const own = try Own.pair(alloc, title, rate, sound[0].items, sound[sides.len - 1].items);
    const Pack = @import("pack.zig");
    own.loop = Pack.loopOf(.read(io, path), own);
    return .{ .own = own, .cut = sound[0].items.len > most };
}

test "files of several kinds are read, with both of their sides" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var file: [44 + 4000 * 4]u8 = undefined;
    wav(&file, 22050, 4000);
    try tmp.dir.writeFile(io, .{ .sub_path = "Käse kick.wav", .data = &file });
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(folder);
    const path = try std.fs.path.join(alloc, &.{ folder, "Käse kick.wav" });
    defer alloc.free(path);
    const x = try read(io, alloc, path);
    defer x.own.destroy();
    try std.testing.expectEqualStrings("Käse kick", x.own.name());
    try std.testing.expect(!x.cut and x.own.sample.rate == 22050);
    try std.testing.expectEqual(4000, x.own.sample.data.len);
    // The audio tracks get both channels, as exactly as they are.
    const whole = try open(alloc, path);
    defer whole.release();
    try std.testing.expectEqualStrings("Käse kick", whole.name.text());
    try std.testing.expect(whole.rate == 22050 and whole.frames.len == 4000);
    for (whole.frames, 0..) |y, i| {
        try std.testing.expectApproxEqAbs(16000.0 / 32768.0 * @sin(@as(f32, @floatFromInt(i)) * 0.1), y[0], 0.0001);
        try std.testing.expectEqual(0, y[1]);
    }
    try std.testing.expect(isSound(path) and isSound("a.BRR") and !isSound("a.txt") and !isSound("wav"));
    // Left is a wave and right is silent. Four bits come this close to it.
    for (x.own.sample.data, 0..) |y, i| try std.testing.expectApproxEqAbs(16000 * @sin(@as(f32, @floatFromInt(i)) * 0.1), @as(f32, @floatFromInt(y)), 2050);
    for (x.own.right.?.sample.clean) |y| try std.testing.expectEqual(0, y);

    const blocks = [_]u8{ 0xb0, 0x7f } ++ @as([7]u8, @splat(0x12)) ++ [_]u8{0x51} ++ @as([8]u8, @splat(0x34)) ++ @as([9]u8, @splat(0));
    for ([_][]const u8{ &blocks, "\x00\x00" ++ blocks }) |data| {
        try tmp.dir.writeFile(io, .{ .sub_path = "a.BRR", .data = data });
        const raw = try std.fs.path.join(alloc, &.{ folder, "a.BRR" });
        defer alloc.free(raw);
        const y = try read(io, alloc, raw);
        defer y.own.destroy();
        // The second block is the last one.
        try std.testing.expectEqual(32, y.own.sample.data.len);
        try std.testing.expectEqual(7 << 11, y.own.sample.data[0]);
        try std.testing.expectEqual(-1 << 11, y.own.sample.data[1]);
    }
    for ([_][]const u8{ "", "not a sound at all", file[0..30], file[0..50] }) |bad| {
        try tmp.dir.writeFile(io, .{ .sub_path = "bad.wav", .data = bad });
        const name = try std.fs.path.join(alloc, &.{ folder, "bad.wav" });
        defer alloc.free(name);
        try std.testing.expectError(error.NotASound, read(io, alloc, name));
        try std.testing.expectError(error.NotASound, open(alloc, name));
    }
    try std.testing.expectError(error.NotASound, read(io, alloc, folder));
    try std.testing.expectError(error.NotASound, read(io, alloc, "/nowhere/at all.wav"));
}
/// A stereo file with a wave on the left, for tests.
pub fn wav(out: []u8, rate: u32, frames: usize) void {
    @memset(out, 0);
    @memcpy(out[0..4], "RIFF");
    @memcpy(out[8..16], "WAVEfmt ");
    @memcpy(out[36..40], "data");
    for ([_][2]u32{ .{ 4, @intCast(out.len - 8) }, .{ 16, 16 }, .{ 20, 2 << 16 | 1 }, .{ 24, rate }, .{ 28, rate * 4 }, .{ 32, 16 << 16 | 4 }, .{ 40, @intCast(frames * 4) } }) |w| std.mem.writeInt(u32, out[w[0]..][0..4], w[1], .little);
    for (0..frames) |i| std.mem.writeInt(i16, out[44 + 4 * i ..][0..2], @intFromFloat(16000 * @sin(@as(f32, @floatFromInt(i)) * 0.1)), .little);
}
test "a WAV file sounds the same through our own reader as through the one of the system" {
    if (File != Apple) return error.SkipZigTest;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(std.testing.allocator, ".zig-cache/tmp/{s}/x.wav", .{tmp.sub_path});
    defer std.testing.allocator.free(path);
    var prng = std.Random.DefaultPrng.init(5);
    const Case = struct { u16, u16, bool };
    for ([_]Case{ .{ 1, 8, false }, .{ 1, 16, false }, .{ 1, 24, true }, .{ 1, 32, false }, .{ 3, 32, false }, .{ 3, 32, true }, .{ 3, 64, false } }) |c| for ([_]u16{ 1, 2, 5 }) |wide| {
        const tag, const bits, const long = c;
        const frame = wide * bits / 8;
        var bytes: [68 + 5 * 8 * 200]u8 = undefined;
        const front: u32 = if (long) 68 else 44;
        const n: u32 = 200 * @as(u32, frame);
        @memcpy(bytes[0..4], "RIFF");
        @memcpy(bytes[8..16], "WAVEfmt ");
        const u32s = [_][2]u32{ .{ 4, front - 8 + n }, .{ 16, front - 28 }, .{ 24, 44100 }, .{ 28, 44100 * @as(u32, frame) }, .{ front - 4, n } };
        for (u32s) |x| std.mem.writeInt(u32, bytes[x[0]..][0..4], x[1], .little);
        for ([_][2]u16{ .{ 20, if (long) 0xfffe else tag }, .{ 22, wide }, .{ 32, frame }, .{ 34, bits } }) |x| std.mem.writeInt(u16, bytes[x[0]..][0..2], x[1], .little);
        if (long) {
            std.mem.writeInt(u16, bytes[36..38], 22, .little);
            std.mem.writeInt(u16, bytes[38..40], bits, .little);
            std.mem.writeInt(u32, bytes[40..44], 0, .little);
            std.mem.writeInt(u16, bytes[44..46], tag, .little);
            @memcpy(bytes[46..60], "\x00\x00\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71");
        }
        @memcpy(bytes[front - 8 ..][0..4], "data");
        const data = bytes[front..][0..n];
        prng.random().bytes(data);
        if (tag == 3) for (0..200 * @as(usize, wide)) |i| {
            const x = prng.random().float(f32) * 2 - 1;
            if (bits == 32) std.mem.writeInt(u32, data[i * 4 ..][0..4], @bitCast(x), .little) else std.mem.writeInt(u64, data[i * 8 ..][0..8], @bitCast(@as(f64, x)), .little);
        };
        try tmp.dir.writeFile(io, .{ .sub_path = "x.wav", .data = bytes[0 .. front + n] });
        const theirs = try Apple.open(path);
        defer theirs.close();
        const ours = try Plain.open(path);
        defer ours.close();
        try std.testing.expect(ours.rate == theirs.rate and ours.wide == wide and theirs.wide == wide);
        var a: [2000]f32 = undefined;
        var b: [2000]f32 = undefined;
        const x = try theirs.next(&a);
        const y = try ours.next(&b);
        try std.testing.expectEqual(200 * @as(usize, wide), x.len);
        try std.testing.expectEqual(x.len, y.len);
        for (x, y) |p, q| try std.testing.expectApproxEqAbs(p, q, 1e-7);
    };
}
test "AIFF and FLAC files sound the same through our own readers as through those of the system" {
    if (File != Apple) return error.SkipZigTest;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const same = struct {
        /// Frames that both gave, or none if the system does not know the file.
        fn f(dir: std.Io.Dir, folder: []const u8, name: []const u8, data: []const u8) !usize {
            try dir.writeFile(std.testing.io, .{ .sub_path = name, .data = data });
            const path = try std.fs.path.join(std.testing.allocator, &.{ folder, name });
            defer std.testing.allocator.free(path);
            const ours = try Plain.open(path);
            defer ours.close();
            const theirs = Apple.open(path) catch return 0;
            defer theirs.close();
            try std.testing.expect(ours.rate == theirs.rate and ours.wide == theirs.wide);
            var a: [6000]f32 = undefined;
            var b: [6000]f32 = undefined;
            var frames: usize = 0;
            while (true) {
                const x = try theirs.next(&a);
                // The system gives as much as it likes at a time.
                const y = try ours.next(b[0..x.len]);
                try std.testing.expectEqual(x.len, y.len);
                if (x.len == 0) return frames;
                for (x, y) |p, q| try std.testing.expectApproxEqAbs(p, q, 1e-7);
                frames += x.len / ours.wide;
            }
        }
    }.f;
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(folder);
    var known: usize = 0;
    for (Flac.samples) |s| {
        const name = try std.fmt.allocPrint(alloc, "{s}.flac", .{s[0]});
        defer alloc.free(name);
        const frames = try same(tmp.dir, folder, name, s[1]);
        if (frames > 0) known += 1;
    }
    // The system reads all of them but perhaps the one with a tag in front.
    try std.testing.expect(known >= Flac.samples.len - 1);
    var prng = std.Random.DefaultPrng.init(9);
    var sound: [300 * 8 * 3]u8 = undefined;
    var file: [sound.len + 100]u8 = undefined;
    const Case = struct { [4]u8, ?[4]u8, u16 };
    known = 0;
    for ([_]Case{ .{ "AIFF".*, null, 8 }, .{ "AIFF".*, null, 16 }, .{ "AIFF".*, null, 24 }, .{ "AIFF".*, null, 32 }, .{ "AIFC".*, "NONE".*, 16 }, .{ "AIFC".*, "sowt".*, 16 }, .{ "AIFC".*, "fl32".*, 32 }, .{ "AIFC".*, "fl64".*, 64 } }) |c| for ([_]u16{ 1, 2, 3 }) |wide| for ([_]bool{ true, false }) |first| {
        const bytes = (c[2] + 7) / 8;
        const data = sound[0 .. 300 * @as(usize, bytes) * wide];
        prng.random().bytes(data);
        if (c[1] != null and c[1].?[0] == 'f') for (0..300 * @as(usize, wide)) |i| {
            const x = prng.random().float(f32) * 2 - 1;
            if (bytes == 4) std.mem.writeInt(u32, data[i * 4 ..][0..4], @bitCast(x), .big) else std.mem.writeInt(u64, data[i * 8 ..][0..8], @bitCast(@as(f64, x)), .big);
        };
        const frames = try same(tmp.dir, folder, if (c[1] == null) "x.aiff" else "x.aifc", Aiff.make(&file, c[0], c[1], wide, c[2], Aiff.rate48, 300, data, first));
        try std.testing.expect(frames == 0 or frames == 300);
        if (frames > 0) known += 1;
    };
    try std.testing.expect(known >= 36);
}
test {
    _ = Wave;
    _ = Aiff;
    _ = Flac;
}
