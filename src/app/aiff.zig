//! Finds the sound in AIFF and AIFF-C files without the help of a system. The numbers are
//! those of a WAV file, mostly with their largest byte first, so `wave.zig` reads them.
//! Of the packed kinds only µ-law and A-law are read.
const std = @import("std");
const Wave = @import("wave.zig");

/// A number of 80 bits, as the rate is written. None if it is no rate that a sound has.
fn extended(b: *const [10]u8) ?f64 {
    const head = std.mem.readInt(u16, b[0..2], .big);
    const digits = std.mem.readInt(u64, b[2..10], .big);
    if (head >> 15 != 0 or digits == 0) return null;
    const power = @as(i32, head) - 16383 - 63;
    if (power < -80 or power > 0) return null;
    return std.math.ldexp(@as(f64, @floatFromInt(digits)), power);
}
/// The file has to stay as long as this does.
pub fn from(file: []const u8) error{NotASound}!Wave {
    const no = error.NotASound;
    if (file.len < 12 or !std.mem.eql(u8, file[0..4], "FORM")) return no;
    const packed_kinds = std.mem.eql(u8, file[8..12], "AIFC");
    if (!packed_kinds and !std.mem.eql(u8, file[8..12], "AIFF")) return no;
    var w: ?Wave = null;
    var frames: u64 = 0;
    var sound: ?[]const u8 = null;
    var at: usize = 12;
    // The parts may come in any order.
    while (at +| 8 <= file.len and (w == null or sound == null)) {
        const name = file[at..][0..4];
        const said: usize = std.mem.readInt(u32, file[at + 4 ..][0..4], .big);
        const body = file[at + 8 ..];
        if (std.mem.eql(u8, name, "SSND")) {
            // A recording that was cut off has less than it says.
            const part = body[0..@min(said, body.len)];
            if (part.len < 8) return no;
            const skip: usize = std.mem.readInt(u32, part[0..4], .big);
            if (skip > part.len - 8) return no;
            sound = part[8 + skip ..];
        } else if (said > body.len) {
            return no;
        } else if (std.mem.eql(u8, name, "COMM")) {
            const part = body[0..said];
            if (part.len < 18) return no;
            const wide = std.mem.readInt(u16, part[0..2], .big);
            const bits = std.mem.readInt(u16, part[6..8], .big);
            const rate = extended(part[8..18]) orelse return no;
            if (wide == 0 or wide > 32 or bits == 0 or bits > 64) return no;
            // A number is as many whole bytes as its bits need, and stands at their top.
            var kind: ?Wave.Kind = switch ((bits + 7) / 8) {
                1 => .i8,
                2 => .i16,
                3 => .i24,
                4 => .i32,
                else => null,
            };
            var big = true;
            if (packed_kinds) {
                if (part.len < 22) return no;
                const how = part[18..22];
                const is = struct {
                    fn f(a: *const [4]u8, comptime b: *const [4]u8) bool {
                        return std.ascii.eqlIgnoreCase(a, b);
                    }
                }.f;
                if (is(how, "sowt")) {
                    big = false;
                } else if (is(how, "fl32")) {
                    kind = if (bits == 32) .f32 else null;
                } else if (is(how, "fl64")) {
                    kind = if (bits == 64) .f64 else null;
                } else if (is(how, "raw ")) {
                    kind = if (bits <= 8) .u8 else null;
                } else if (is(how, "ulaw")) {
                    kind = .ulaw;
                } else if (is(how, "alaw")) {
                    kind = .alaw;
                } else if (is(how, "in24")) {
                    kind = .i24;
                } else if (is(how, "in32")) {
                    kind = .i32;
                } else if (!is(how, "NONE") and !is(how, "twos")) return no;
            }
            // Whole numbers of more than 32 bits do not exist.
            frames = std.mem.readInt(u32, part[2..6], .big);
            w = .{ .rate = rate, .wide = wide, .kind = kind orelse return no, .big = big, .data = &.{} };
        }
        // A part may say more than a machine of 32 bits can count. Then the file ends here.
        at +|= 8 +| said +| said % 2;
    }
    var got = w orelse return no;
    const all = sound orelse return no;
    const frame = Wave.size(got.kind) * got.wide;
    const n: usize = @intCast(@min(frames * frame, all.len));
    got.data = all[0 .. n - n % frame];
    return got;
}

/// A file for tests, with its parts in one of two orders.
pub fn make(out: []u8, kind: [4]u8, how: ?[4]u8, wide: u16, bits: u16, rate: [10]u8, frames: u32, sound: []const u8, first: bool) []u8 {
    var n: usize = 12;
    @memcpy(out[0..4], "FORM");
    @memcpy(out[8..12], &kind);
    const comm = struct {
        fn f(o: []u8, w: u16, b: u16, r: [10]u8, count: u32, h: ?[4]u8) usize {
            @memcpy(o[0..4], "COMM");
            std.mem.writeInt(u32, o[4..8], if (h == null) 18 else 24, .big);
            std.mem.writeInt(u16, o[8..10], w, .big);
            std.mem.writeInt(u32, o[10..14], count, .big);
            std.mem.writeInt(u16, o[14..16], b, .big);
            @memcpy(o[16..26], &r);
            if (h) |x| {
                @memcpy(o[26..30], &x);
                // Its name in words, which nobody reads.
                @memcpy(o[30..32], "\x00\x00");
                return 32;
            }
            return 26;
        }
    }.f;
    if (first) n += comm(out[n..], wide, bits, rate, frames, how);
    // An odd part that no reader knows, with the byte that fills it up.
    @memcpy(out[n..][0..12], "ANNO\x00\x00\x00\x03abc\x00");
    n += 12;
    @memcpy(out[n..][0..4], "SSND");
    std.mem.writeInt(u32, out[n + 4 ..][0..4], @intCast(8 + 2 + sound.len), .big);
    // Two bytes before the sound that do not belong to it.
    std.mem.writeInt(u32, out[n + 8 ..][0..4], 2, .big);
    std.mem.writeInt(u32, out[n + 12 ..][0..4], 0, .big);
    @memcpy(out[n + 16 ..][0..2], "\x7f\x7f");
    @memcpy(out[n + 18 ..][0..sound.len], sound);
    n += 18 + sound.len;
    if (n % 2 == 1) {
        out[n] = 0;
        n += 1;
    }
    if (!first) n += comm(out[n..], wide, bits, rate, frames, how);
    std.mem.writeInt(u32, out[4..8], @intCast(n - 8), .big);
    return out[0..n];
}
pub const rate48 = "\x40\x0e\xbb\x80\x00\x00\x00\x00\x00\x00".*;
test "every kind of number comes out, wherever the parts of the file are" {
    var room: [16]f32 = undefined;
    var file: [200]u8 = undefined;
    for ([_]bool{ true, false }) |first| {
        var w = try from(make(&file, "AIFF".*, null, 2, 16, rate48, 2, "\x40\x00\xc0\x00\x80\x00\x7f\xff", first));
        try std.testing.expect(w.rate == 48000 and w.wide == 2);
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.5, -1, 32767.0 / 32768.0 }, w.next(&room));
        try std.testing.expectEqual(0, w.next(&room).len);
        // The other way around, as Macs with Intel processors wrote them.
        w = try from(make(&file, "AIFC".*, "sowt".*, 2, 16, rate48, 2, "\x00\x40\x00\xc0\x00\x80\xff\x7f", first));
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.5, -1, 32767.0 / 32768.0 }, w.next(&room));
        w = try from(make(&file, "AIFF".*, null, 1, 8, rate48, 3, "\x40\x80\x7f", first));
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -1, 127.0 / 128.0 }, w.next(&room));
        w = try from(make(&file, "AIFC".*, "raw ".*, 1, 8, rate48, 3, "\xc0\x00\xff", first));
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -1, 127.0 / 128.0 }, w.next(&room));
        // Twelve bits stand at the top of two bytes.
        w = try from(make(&file, "AIFF".*, null, 1, 12, rate48, 2, "\x40\x00\xc0\x00", first));
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.5 }, w.next(&room));
        w = try from(make(&file, "AIFF".*, null, 1, 24, rate48, 2, "\x40\x00\x00\x80\x00\x00", first));
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -1 }, w.next(&room));
        w = try from(make(&file, "AIFC".*, "NONE".*, 1, 32, rate48, 1, "\xc0\x00\x00\x00", first));
        try std.testing.expectEqualSlices(f32, &.{-0.5}, w.next(&room));
        w = try from(make(&file, "AIFC".*, "fl32".*, 1, 32, rate48, 2, "\x3f\x00\x00\x00\xbe\x80\x00\x00", first));
        try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.25 }, w.next(&room));
        w = try from(make(&file, "AIFC".*, "FL64".*, 1, 64, rate48, 1, "\x3f\xe0\x00\x00\x00\x00\x00\x00", first));
        try std.testing.expectEqualSlices(f32, &.{0.5}, w.next(&room));
        // Fewer frames than the sound has room for, and more.
        w = try from(make(&file, "AIFF".*, null, 1, 16, rate48, 1, "\x40\x00\xc0\x00", first));
        try std.testing.expectEqual(1, w.next(&room).len);
        w = try from(make(&file, "AIFF".*, null, 1, 16, rate48, 900, "\x40\x00\xc0\x00\x11", first));
        try std.testing.expectEqual(2, w.next(&room).len);
        // Packed sound, and numbers that do not exist.
        try std.testing.expectError(error.NotASound, from(make(&file, "AIFC".*, "ima4".*, 1, 8, rate48, 2, "ab", first)));
        try std.testing.expectError(error.NotASound, from(make(&file, "AIFF".*, null, 1, 40, rate48, 1, "abcde", first)));
        try std.testing.expectError(error.NotASound, from(make(&file, "AIFF".*, null, 0, 16, rate48, 1, "ab", first)));
        try std.testing.expectError(error.NotASound, from(make(&file, "AIFC".*, "fl32".*, 1, 16, rate48, 1, "ab", first)));
        try std.testing.expectError(error.NotASound, from(make(&file, "AIFC".*, "NONE".*, 1, 64, rate48, 1, "abcdefgh", first)));
    }
    try std.testing.expectEqual(44100, extended("\x40\x0e\xac\x44\x00\x00\x00\x00\x00\x00").?);
    try std.testing.expectEqual(22050.5, extended("\x40\x0d\xac\x45\x00\x00\x00\x00\x00\x00").?);
    try std.testing.expectEqual(null, extended("\xc0\x0e\xac\x44\x00\x00\x00\x00\x00\x00"));
    try std.testing.expectEqual(null, extended("\x7f\xff\xac\x44\x00\x00\x00\x00\x00\x00"));
    try std.testing.expectEqual(null, extended("\x40\x0e\x00\x00\x00\x00\x00\x00\x00\x00"));
}
test "a sound that says it has no end is the last part, and nothing behind it is read" {
    var file: [200]u8 = undefined;
    // The sound comes first here, so the reader has to step over it to find the rest.
    const good = make(&file, "AIFF".*, null, 1, 16, rate48, 2, "\x40\x00\xc0\x00", false);
    // It lies behind the part that no reader knows.
    try std.testing.expectEqualStrings("SSND", good[24..28]);
    _ = try from(good);
    // On a machine of 32 bits these steps came around to the start of the file.
    for ([_]u32{ 0xffff_ffff, 0xffff_fffe, 0xffff_fff8, 0xffff_fff7, 0xffff_ffe0, 0xffff_ffd8 }) |said| {
        std.mem.writeInt(u32, good[28..32], said, .big);
        try std.testing.expectError(error.NotASound, from(good));
    }
}
test "a file that is damaged is none, wherever it is cut or changed" {
    var file: [200]u8 = undefined;
    var room: [16]f32 = undefined;
    var prng = std.Random.DefaultPrng.init(3);
    for ([_]bool{ true, false }) |first| {
        const good = make(&file, "AIFC".*, "sowt".*, 2, 16, rate48, 2, "\x00\x40\x00\xc0\x00\x80\xff\x7f", first);
        for (0..good.len) |n| if (from(good[0..n])) |x| {
            var y = x;
            _ = y.next(&room);
        } else |_| {};
        var bytes: [200]u8 = undefined;
        for (0..20_000) |_| {
            @memcpy(bytes[0..good.len], good);
            for (0..3) |_| bytes[prng.random().uintLessThan(usize, good.len)] = prng.random().int(u8);
            var y = from(bytes[0..good.len]) catch continue;
            while (y.next(&room).len > 0) {}
        }
    }
}
