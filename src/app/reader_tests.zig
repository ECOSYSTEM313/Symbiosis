//! Files made up here, whole and damaged. What our readers give for files that the system
//! wrote is compared in `sound.zig`.
const std = @import("std");
const Reader = @import("reader.zig");
const Mp4 = @import("mp4.zig");
const Caf = @import("caf.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

/// Small files that the encoders of macOS made, 2,000 frames each: a wave with a little
/// noise, silence in the middle, and noise alone, which cannot be made any smaller.
pub const samples = [_]struct { name: []const u8, wide: u32, bits: u32, file: []const u8 }{
    .{ .name = "stereo-16.m4a", .wide = 2, .bits = 16, .file = @embedFile("assets/alac/stereo-16.m4a") },
    .{ .name = "stereo-24.m4a", .wide = 2, .bits = 24, .file = @embedFile("assets/alac/stereo-24.m4a") },
    .{ .name = "mono-20.caf", .wide = 1, .bits = 20, .file = @embedFile("assets/alac/mono-20.caf") },
    .{ .name = "stereo-32.caf", .wide = 2, .bits = 32, .file = @embedFile("assets/alac/stereo-32.caf") },
    .{ .name = "six-16.caf", .wide = 6, .bits = 16, .file = @embedFile("assets/alac/six-16.caf") },
};
/// The sound in them, as whole numbers with 32 bits of which the lowest are zero. No
/// float is made on the way, so it is the same on every computer.
pub fn signal(bits: u6, wide: usize, frames: usize, out: []i32) void {
    var x: u32 = 0x1234567;
    var phase: u32 = 0;
    for (0..frames) |i| {
        phase +%= 41_000_000 + @as(u32, @intCast(i)) * 9_000;
        for (0..wide) |c| {
            x ^= x << 13;
            x ^= x >> 17;
            x ^= x << 5;
            const noise: i32 = @bitCast(x);
            // A triangle, a little later on each side.
            const p: i32 = @bitCast(phase +% @as(u32, @intCast(c)) * 90_000_000);
            const tone = if (p > 1 << 30) std.math.maxInt(i32) - p else if (p < -(1 << 30)) std.math.minInt(i32) - p else p;
            const y = switch (i * 5 / frames) {
                0, 1 => tone + (noise >> 12),
                2 => 0,
                3 => (tone >> 3) + (noise >> 9),
                else => noise,
            };
            out[i * wide + c] = y >> @intCast(32 - bits) << @intCast(32 - bits);
        }
    }
}
/// All that a file has, as floats.
fn whole(file: []const u8) ![]f32 {
    const r = try Reader.from(alloc, try alloc.dupe(u8, file));
    defer r.close();
    var all: std.ArrayList(f32) = .empty;
    errdefer all.deinit(alloc);
    var room: [1001]f32 = undefined;
    while (true) {
        const got = try r.next(&room);
        if (got.len == 0) return all.toOwnedSlice(alloc);
        try all.appendSlice(alloc, got);
    }
}
test "Apple Lossless files come out with every sample as it went in" {
    for (samples) |s| {
        errdefer std.debug.print("{s}\n", .{s.name});
        var want: [2000 * 6]i32 = undefined;
        signal(@intCast(s.bits), s.wide, 2000, want[0 .. 2000 * s.wide]);
        try equal(.alac, Reader.kindOf(s.file).?);
        const got = try whole(s.file);
        defer alloc.free(got);
        try equal(2000 * s.wide, got.len);
        for (want[0..got.len], got) |x, y| try equal(@as(f32, @floatCast(@as(f64, @floatFromInt(x)) / (1 << 31))), y);
    }
}
test "a lossless file that is damaged is none or ends early, wherever it is cut or changed" {
    var prng = std.Random.DefaultPrng.init(11);
    const r = prng.random();
    for (samples) |s| {
        const bytes = try alloc.dupe(u8, s.file);
        defer alloc.free(bytes);
        for (0..60) |i| if (whole(s.file[0 .. s.file.len * i / 60])) |x| alloc.free(x) else |_| {};
        for (0..400) |k| {
            @memcpy(bytes, s.file);
            // Half of the time only its tables, which say where everything is.
            const from: usize = if (k % 2 == 0) 0 else if (Mp4.is(bytes)) bytes.len -| 700 else 0;
            const to = if (k % 2 == 0) bytes.len else @min(bytes.len, from + 700);
            for (0..3) |_| bytes[r.intRangeLessThan(usize, from, to)] = r.int(u8);
            if (whole(bytes)) |x| alloc.free(x) else |_| {}
        }
    }
}
fn put(list: *std.ArrayList(u8), comptime format: []const u8, values: anytype) !void {
    inline for (format, 0..) |f, i| {
        const v = values[i];
        switch (f) {
            's' => try list.appendSlice(alloc, v),
            'l' => try list.appendSlice(alloc, &std.mem.toBytes(std.mem.nativeToLittle(u64, v))),
            'q' => try list.appendSlice(alloc, &std.mem.toBytes(std.mem.nativeToBig(u64, v))),
            'd' => try list.appendSlice(alloc, &std.mem.toBytes(std.mem.nativeToBig(u32, v))),
            else => unreachable,
        }
    }
}
fn heard(file: []const u8, want: []const f32) !void {
    const got = try whole(file);
    defer alloc.free(got);
    try std.testing.expectEqualSlices(f32, want, got);
}
test "AU, CAF and Wave64 files with plain numbers" {
    var f: std.ArrayList(u8) = .empty;
    defer f.deinit(alloc);
    try put(&f, "sdddddsss", .{ ".snd", 28, 0xffffffff, 3, 48000, 2, "note", "\x40\x00\xc0\x00", "\x80\x00\x7f\xff\x01" });
    try equal(.au, Reader.kindOf(f.items).?);
    try heard(f.items, &.{ 0.5, -0.5, -1, 32767.0 / 32768.0 });
    // As telephones do it. The two ends of each scale and both zeros.
    f.items[15] = 1;
    f.items[23] = 1;
    f.shrinkRetainingCapacity(28);
    try f.appendSlice(alloc, "\x00\x80\x7f\xff");
    try heard(f.items, &.{ -32124.0 / 32768.0, 32124.0 / 32768.0, 0, 0 });
    f.items[15] = 27;
    f.shrinkRetainingCapacity(28);
    try f.appendSlice(alloc, "\x2a\xaa\xd5\x55");
    try heard(f.items, &.{ -32256.0 / 32768.0, 32256.0 / 32768.0, 8.0 / 32768.0, -8.0 / 32768.0 });
    f.items[15] = 23;
    try std.testing.expectError(error.NotASound, whole(f.items));

    f.clearRetainingCapacity();
    // Little numbers, and a last part that does not say how long it is.
    try put(&f, "ssqqsdddddsqds", .{ "caff\x00\x01\x00\x00", "desc", 32, @as(u64, @bitCast(@as(f64, 44100))), "lpcm", 2, 4, 1, 2, 16, "data", ~@as(u64, 0), 0, "\x00\x40\x00\xc0" });
    try equal(.caf, Reader.kindOf(f.items).?);
    try heard(f.items, &.{ 0.5, -0.5 });
    // Any other part has to say so.
    @memcpy(f.items[8..12], "free");
    try std.testing.expectError(error.NotASound, whole(f.items));

    f.clearRetainingCapacity();
    const guid = "\xf3\xac\xd3\x11\x8c\xd1\x00\xc0\x4f\x8e\xdb\x8a";
    try put(&f, "slssssls", .{ "riff\x2e\x91\xcf\x11\xa5\xd6\x28\xdb\x04\xc1\x00\x00", 0, "wave", guid, "junk", guid, 27, "abc\x00\x00\x00\x00\x00" });
    try put(&f, "ssls", .{ "fmt ", guid, 40, "\x01\x00\x01\x00\x80\xbb\x00\x00\x00\x77\x01\x00\x02\x00\x10\x00" });
    try put(&f, "ssls", .{ "data", guid, 28, "\x00\x40\x00\xc0" });
    try equal(.w64, Reader.kindOf(f.items).?);
    try heard(f.items, &.{ 0.5, -0.5 });
    // Nothing in these files may be believed.
    var prng = std.Random.DefaultPrng.init(4);
    const good = try alloc.dupe(u8, f.items);
    defer alloc.free(good);
    for (0..20_000) |_| {
        @memcpy(f.items, good);
        for (0..3) |_| f.items[prng.random().uintLessThan(usize, good.len)] = prng.random().int(u8);
        if (whole(f.items)) |x| alloc.free(x) else |_| {}
    }
}
test "what cannot be read is still known by name" {
    const Case = struct { []const u8, ?Reader.Kind };
    for ([_]Case{
        .{ "ID3\x03\x00\x00\x00\x00\x00\x04abcd\xff\xfb\x90\x64", .mp3 },
        .{ "\xff\xfb\x90\x64", .mp3 },
        .{ "\xff\xf3\x40\xc0", .mp3 },
        .{ "\xff\xf1\x50\x80", .aac },
        .{ "ID3\x04\x00\x00\x00\x00\x00\x02abfLaC", .flac },
        // The rest of a tag that is longer than what is there.
        .{ "ID3\x04\x00\x00\x00\x7f\x7f\x7f", .mp3 },
        .{ "OggS\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01\x1e\x01vorbis", .vorbis },
        .{ "OggS\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01\x13OpusHead", .opus },
        .{ "\x30\x26\xb2\x75\x8e\x66\xcf\x11\xa6\xd9", .wma },
        .{ "MAC \x96\x0f", .ape },
        .{ "MThd\x00\x00\x00\x06", .midi },
        .{ "\x00\x00\x00\x10ftypM4A \x00\x00\x00\x00", .mp4 },
        .{ "\xff\xff\xff\xff", null },
        .{ "", null },
        .{ "not a sound at all", null },
    }) |c| try equal(c[1], Reader.kindOf(c[0]));
    // Each of them has a name to say, and none of these is taken for a sound.
    for (std.enums.values(Reader.Kind)) |k| try expect(k.word().len > 1);
    try std.testing.expectError(error.NotASound, whole("\xff\xfb\x90\x64"));
}
