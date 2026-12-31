//! Reads WAV files without the help of a system: whole numbers of 8 to 32 bits, and floats.
//! Everything that Symbiosis records and exports is one of these. AIFF, CAF and AU files
//! have the same numbers, and `aiff.zig` and `caf.zig` find them. So does µ-law and A-law.
const std = @import("std");
const Wave = @This();

pub const Kind = enum { u8, i8, i16, i24, i32, f32, f64, ulaw, alaw };
rate: f64,
wide: u32,
kind: Kind,
/// The largest byte of a number comes first, as in AIFF.
big: bool = false,
/// The part of the file with the sound.
data: []const u8,
at: usize = 0,

pub fn size(k: Kind) usize {
    return switch (k) {
        .u8, .i8, .ulaw, .alaw => 1,
        .i16 => 2,
        .i24 => 3,
        .i32, .f32 => 4,
        .f64 => 8,
    };
}
/// The file has to stay as long as this does.
pub fn from(file: []const u8) error{NotASound}!Wave {
    const no = error.NotASound;
    if (file.len < 12 or !std.mem.eql(u8, file[8..12], "WAVE")) return no;
    // The second kind may be longer than 4 GB, and says that in a part of its own.
    const long = std.mem.eql(u8, file[0..4], "RF64");
    if (!long and !std.mem.eql(u8, file[0..4], "RIFF")) return no;
    var w: ?Wave = null;
    var real: ?u64 = null;
    var at: usize = 12;
    while (at + 8 <= file.len) {
        const name = file[at..][0..4];
        const said = std.mem.readInt(u32, file[at + 4 ..][0..4], .little);
        const body = file[at + 8 ..];
        if (std.mem.eql(u8, name, "data")) {
            var got = w orelse return no;
            const length = if (long and said == 0xffffffff) real orelse body.len else said;
            // A recording that was cut off has less than it says.
            const n: usize = @intCast(@min(length, body.len));
            got.data = body[0 .. n - n % (size(got.kind) * got.wide)];
            return got;
        }
        if (said > body.len) return no;
        const part = body[0..said];
        if (std.mem.eql(u8, name, "ds64") and part.len >= 16) real = std.mem.readInt(u64, part[8..16], .little);
        if (std.mem.eql(u8, name, "fmt ")) {
            w = try format(part);
        }
        at += 8 + @as(usize, said) + said % 2;
    }
    return no;
}
/// What kind of numbers they are, without the numbers.
fn format(part: []const u8) error{NotASound}!Wave {
    if (part.len < 16) return error.NotASound;
    const word = struct {
        fn f(b: []const u8, i: usize) u16 {
            return std.mem.readInt(u16, b[i..][0..2], .little);
        }
    }.f;
    const tag = if (word(part, 0) == 0xfffe and part.len >= 26) word(part, 24) else word(part, 0);
    const kind: Kind = switch (tag) {
        1 => switch (word(part, 14)) {
            8 => .u8,
            16 => .i16,
            24 => .i24,
            32 => .i32,
            else => return error.NotASound,
        },
        3 => switch (word(part, 14)) {
            32 => .f32,
            64 => .f64,
            else => return error.NotASound,
        },
        6 => .alaw,
        7 => .ulaw,
        else => return error.NotASound,
    };
    const wide = word(part, 2);
    if (wide == 0 or wide > 32 or word(part, 12) != wide * size(kind)) return error.NotASound;
    return .{ .rate = @floatFromInt(std.mem.readInt(u32, part[4..8], .little)), .wide = wide, .kind = kind, .data = &.{} };
}
/// How a file in the format of Sonic Foundry begins, which counts with 64 bits.
pub const long_riff = "riff\x2e\x91\xcf\x11\xa5\xd6\x28\xdb\x04\xc1\x00\x00".*;
/// Its parts have names of 16 bytes, of which the first four say enough, and their
/// lengths count the name and themselves.
pub fn sonic(file: []const u8) error{NotASound}!Wave {
    if (file.len < 40 or !std.mem.eql(u8, file[24..28], "wave")) return error.NotASound;
    var w: ?Wave = null;
    var at: usize = 40;
    while (at <= file.len and file.len - at >= 24) {
        const said = std.mem.readInt(u64, file[at + 16 ..][0..8], .little);
        if (said < 24) return error.NotASound;
        const n: usize = @intCast(@min(said, file.len - at));
        const part = file[at + 24 .. at + n];
        if (std.mem.eql(u8, file[at..][0..4], "fmt ")) w = try format(part);
        if (std.mem.eql(u8, file[at..][0..4], "data")) {
            var got = w orelse return error.NotASound;
            got.data = part[0 .. part.len - part.len % (size(got.kind) * got.wide)];
            return got;
        }
        at += std.mem.alignForward(usize, n, 8);
    }
    return error.NotASound;
}
/// Telephones have eight bits, with finer steps where it is quiet.
fn ulaw(b: u8) i16 {
    const x = ~b;
    const y = ((@as(i16, x & 15) << 3) + 0x84) << @intCast(x >> 4 & 7);
    return if (x & 0x80 != 0) 0x84 - y else y - 0x84;
}
fn alaw(b: u8) i16 {
    const x = b ^ 0x55;
    const step = x >> 4 & 7;
    const y = (@as(i16, x & 15) << 4) + 8;
    const z = if (step == 0) y else (y + 0x100) << @intCast(step - 1);
    return if (x & 0x80 != 0) z else -z;
}
/// The next few frames, or none at the end.
pub fn next(w: *Wave, part: []f32) []const f32 {
    const step = size(w.kind);
    const n = @min(part.len / w.wide * w.wide, (w.data.len - w.at) / step);
    const end: std.builtin.Endian = if (w.big) .big else .little;
    for (part[0..n], 0..) |*y, i| {
        const b = w.data[w.at + i * step ..];
        const x: f64 = switch (w.kind) {
            .u8 => (@as(f64, @floatFromInt(b[0])) - 128) / 128,
            .i8 => @as(f64, @floatFromInt(@as(i8, @bitCast(b[0])))) / (1 << 7),
            .i16 => @as(f64, @floatFromInt(std.mem.readInt(i16, b[0..2], end))) / (1 << 15),
            .i24 => @as(f64, @floatFromInt(std.mem.readInt(i24, b[0..3], end))) / (1 << 23),
            .i32 => @as(f64, @floatFromInt(std.mem.readInt(i32, b[0..4], end))) / (1 << 31),
            .f32 => @as(f32, @bitCast(std.mem.readInt(u32, b[0..4], end))),
            .f64 => @bitCast(std.mem.readInt(u64, b[0..8], end)),
            .ulaw => @as(f64, @floatFromInt(ulaw(b[0]))) / (1 << 15),
            .alaw => @as(f64, @floatFromInt(alaw(b[0]))) / (1 << 15),
        };
        y.* = if (std.math.isFinite(x)) @floatCast(x) else 0;
    }
    w.at += n * step;
    return part[0..n];
}

test "a file that is damaged is none, wherever it is cut or changed" {
    const good = "RIFF\x2c\x00\x00\x00WAVEjunk\x01\x00\x00\x00x\x00fmt \x10\x00\x00\x00\x01\x00\x02\x00\x80\xbb\x00\x00\x00\xee\x02\x00\x04\x00\x10\x00data\x08\x00\x00\x00\x00\x40\x00\xc0\x00\x80\xff\x7f";
    var w = try from(good);
    var room: [16]f32 = undefined;
    try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.5, -1, 32767.0 / 32768.0 }, w.next(&room));
    try std.testing.expectEqual(0, w.next(&room).len);
    try std.testing.expect(w.rate == 48000 and w.wide == 2);
    // Without its last bytes it still has a frame.
    w = try from(good[0 .. good.len - 3]);
    try std.testing.expectEqual(2, w.next(&room).len);
    var bytes: [good.len]u8 = undefined;
    for (0..good.len) |n| if (from(good[0..n])) |x| {
        var y = x;
        _ = y.next(&room);
    } else |_| {};
    var prng = std.Random.DefaultPrng.init(3);
    for (0..20_000) |_| {
        @memcpy(&bytes, good);
        for (0..3) |_| bytes[prng.random().uintLessThan(usize, bytes.len)] = prng.random().int(u8);
        var y = from(&bytes) catch continue;
        while (y.next(&room).len > 0) {}
    }
}
test "a sound that goes on behind the length of the whole file is read to its end" {
    // Some programs add a part and forget to say so at the top. Here it says 36 bytes, as
    // if there were no sound at all.
    const file = "RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x80\xbb\x00\x00\x00\x77\x01\x00\x02\x00\x10\x00data\x06\x00\x00\x00\x00\x40\x00\xc0\x00\x20";
    var w = try from(file);
    var room: [8]f32 = undefined;
    try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.5, 0.25 }, w.next(&room));
}
