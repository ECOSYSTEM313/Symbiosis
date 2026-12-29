//! Reads FLAC files without the help of a system, after the format's description in
//! RFC 9639: every kind of block that a file may have, with 4 to 32 bits and one to eight
//! channels. A file that is damaged or cut off ends where the damage begins.
const std = @import("std");
const Flac = @This();

alloc: std.mem.Allocator,
rate: f64,
wide: u32,
bits: u32,
/// Frames in the whole file, or none if it does not say.
frames: u64,
/// Of all samples as the file was made from them, or zeros if it does not say.
sum: [16]u8,
/// The part of the file with the sound.
data: []const u8,
at: usize = 0,
/// One block, channel after channel.
room: []i64,
/// The longest block that fits.
most: usize,
/// Frames in the block, and how many of them have been given out.
have: usize = 0,
used: usize = 0,
given: u64 = 0,
over: bool = false,

const Bad = error{Bad};
/// Reads bits from the left end of each byte.
const Bits = struct {
    data: []const u8,
    at: usize,
    /// The next bits are at its top, and what is not yet read is zero.
    cache: u64 = 0,
    count: u32 = 0,

    fn fill(b: *Bits) void {
        while (b.count <= 56 and b.at < b.data.len) {
            b.cache |= @as(u64, b.data[b.at]) << @intCast(56 - b.count);
            b.at += 1;
            b.count += 8;
        }
    }
    /// Up to 56 of them.
    fn read(b: *Bits, n: u32) Bad!u64 {
        if (n == 0) return 0;
        if (b.count < n) {
            b.fill();
            if (b.count < n) return error.Bad;
        }
        const x = b.cache >> @intCast(64 - n);
        b.cache <<= @intCast(n);
        b.count -= n;
        return x;
    }
    fn signed(b: *Bits, n: u32) Bad!i64 {
        const x = try b.read(n);
        const up: u6 = @intCast(64 - n);
        return @as(i64, @bitCast(x << up)) >> up;
    }
    /// How many zeros stand before the next one, which is read as well.
    fn zeros(b: *Bits) Bad!u32 {
        var n: u32 = 0;
        while (true) {
            if (b.count == 0) {
                b.fill();
                if (b.count == 0) return error.Bad;
            }
            const z: u32 = @clz(b.cache);
            if (z < b.count) {
                // Two steps, because nothing can be moved by all 64.
                b.cache = (b.cache << @intCast(z)) << 1;
                b.count -= z + 1;
                return n + z;
            }
            n += b.count;
            b.cache = 0;
            b.count = 0;
            // No sound needs this many, and with fewer no number below overflows.
            if (n >= 1 << 28) return error.Bad;
        }
    }
    /// Where the next whole byte is. What is left of the current one is dropped.
    fn byte(b: *Bits) usize {
        const part = b.count % 8;
        b.cache <<= @intCast(part);
        b.count -= part;
        return b.at - b.count / 8;
    }
};

fn table(comptime T: type, comptime poly: T) [256]T {
    @setEvalBranchQuota(10_000);
    var all: [256]T = undefined;
    const top = @bitSizeOf(T) - 1;
    for (&all, 0..) |*x, i| {
        var c: T = @as(T, @intCast(i)) << (top - 7);
        for (0..8) |_| c = if (c >> top != 0) (c << 1) ^ poly else c << 1;
        x.* = c;
    }
    return all;
}
const crc8 = table(u8, 0x07);
const crc16 = table(u16, 0x8005);
fn check8(bytes: []const u8) u8 {
    var c: u8 = 0;
    for (bytes) |x| c = crc8[c ^ x];
    return c;
}
fn check16(bytes: []const u8) u16 {
    var c: u16 = 0;
    for (bytes) |x| c = (c << 8) ^ crc16[(c >> 8) ^ x];
    return c;
}

/// The file has to stay as long as this does.
pub fn init(alloc: std.mem.Allocator, whole: []const u8) error{ NotASound, OutOfMemory }!Flac {
    const no = error.NotASound;
    var file = whole;
    // Some have a tag for players in front of them.
    if (file.len >= 10 and std.mem.eql(u8, file[0..3], "ID3")) {
        var n: usize = 10;
        for (file[6..10]) |x| if (x >= 0x80) return no;
        n += @as(usize, file[6]) << 21 | @as(usize, file[7]) << 14 | @as(usize, file[8]) << 7 | file[9];
        if (file[5] & 0x10 != 0) n += 10;
        if (n > file.len) return no;
        file = file[n..];
    }
    if (file.len < 4 or !std.mem.eql(u8, file[0..4], "fLaC")) return no;
    var f: ?Flac = null;
    var at: usize = 4;
    while (true) {
        if (at + 4 > file.len) return no;
        const kind = file[at] & 0x7f;
        const n: usize = std.mem.readInt(u24, file[at + 1 ..][0..3], .big);
        if (n > file.len - at - 4) return no;
        const part = file[at + 4 ..][0..n];
        if (kind == 0 and f == null) {
            if (n < 34) return no;
            const packed_: u64 = std.mem.readInt(u64, part[10..18], .big);
            const most = std.mem.readInt(u16, part[2..4], .big);
            const rate: u32 = @intCast(packed_ >> 44);
            if (most == 0 or rate == 0) return no;
            f = .{
                .alloc = alloc,
                .rate = @floatFromInt(rate),
                .wide = @intCast((packed_ >> 41 & 7) + 1),
                .bits = @intCast((packed_ >> 36 & 31) + 1),
                .frames = packed_ & ((1 << 36) - 1),
                .sum = part[18..34].*,
                .data = &.{},
                .room = &.{},
                .most = most,
            };
            if (f.?.bits < 4) return no;
        }
        at += 4 + n;
        if (file[at - 4 - n] & 0x80 != 0) break;
    }
    var got = f orelse return no;
    got.data = file[at..];
    got.room = try alloc.alloc(i64, got.wide * got.most);
    return got;
}
pub fn deinit(f: *Flac) void {
    f.alloc.free(f.room);
    f.* = undefined;
}

/// One channel of the block that was read last.
pub fn channel(f: *const Flac, c: usize) []const i64 {
    return f.room[c * f.most ..][0..f.have];
}
/// Reads the next block. False at the end, and where the file is damaged.
pub fn block(f: *Flac) bool {
    if (f.over) return false;
    f.have = 0;
    f.used = 0;
    const n = f.frame() catch 0;
    // Some files say how long they are, and their last block may have more.
    const left = if (f.frames > 0) f.frames - @min(f.frames, f.given) else n;
    f.have = @intCast(@min(n, left));
    f.given += f.have;
    f.over = f.have == 0;
    return !f.over;
}
/// The frames of the next block, which is then in `room`.
fn frame(f: *Flac) Bad!usize {
    const bad = error.Bad;
    var b = Bits{ .data = f.data, .at = f.at };
    if (try b.read(15) != 0x7ffc) return bad;
    _ = try b.read(1);
    const size_code = try b.read(4);
    const rate_code = try b.read(4);
    const plan: u32 = @intCast(try b.read(4));
    const depth = try b.read(3);
    if (try b.read(1) != 0) return bad;
    // The number of the block, written as one long letter.
    const first: u8 = @intCast(try b.read(8));
    const more = @clz(~first);
    if (more == 1 or more == 8) return bad;
    for (1..@max(1, more)) |_| if (try b.read(8) >> 6 != 2) return bad;
    const n: usize = @intCast(switch (size_code) {
        0 => return bad,
        1 => 192,
        2...5 => @as(u64, 576) << @intCast(size_code - 2),
        6 => try b.read(8) + 1,
        7 => try b.read(16) + 1,
        else => @as(u64, 256) << @intCast(size_code - 8),
    });
    switch (rate_code) {
        12 => _ = try b.read(8),
        13, 14 => _ = try b.read(16),
        15 => return bad,
        else => {},
    }
    const head = b.byte();
    if (try b.read(8) != check8(f.data[f.at..head])) return bad;
    if (n > f.most) return bad;
    if (if (plan < 8) plan + 1 != f.wide else plan > 10 or f.wide != 2) return bad;
    const said: u32 = switch (depth) {
        0 => f.bits,
        1 => 8,
        2 => 12,
        4 => 16,
        5 => 20,
        6 => 24,
        7 => 32,
        else => return bad,
    };
    if (said != f.bits) return bad;
    for (0..f.wide) |c| {
        // The difference of two channels needs one bit more than they do.
        const side = (plan == 8 and c == 1) or (plan == 9 and c == 0) or (plan == 10 and c == 1);
        try f.lane(&b, f.room[c * f.most ..][0..n], f.bits + @intFromBool(side));
    }
    const end = b.byte();
    if (try b.read(16) != check16(f.data[f.at..end])) return bad;
    f.at = end + 2;
    if (plan >= 8) {
        const one = f.room[0..n];
        const two = f.room[f.most..][0..n];
        for (one, two) |*x, *y| switch (plan) {
            8 => y.* = x.* -% y.*,
            9 => x.* = x.* +% y.*,
            else => {
                const mid = (x.* << 1) | (y.* & 1);
                const diff = y.*;
                x.* = (mid +% diff) >> 1;
                y.* = (mid -% diff) >> 1;
            },
        };
    }
    return n;
}
/// One channel of a block.
fn lane(_: *const Flac, b: *Bits, out: []i64, depth: u32) Bad!void {
    const bad = error.Bad;
    if (try b.read(1) != 0) return bad;
    const kind: u32 = @intCast(try b.read(6));
    // Low bits that are zero in every sample are left out.
    const spare: u32 = if (try b.read(1) == 1) try b.zeros() + 1 else 0;
    if (spare >= depth) return bad;
    const bits = depth - spare;
    switch (kind) {
        0 => @memset(out, try b.signed(bits)),
        1 => for (out) |*x| {
            x.* = try b.signed(bits);
        },
        8...12 => {
            const order = kind - 8;
            if (order > out.len) return bad;
            for (out[0..order]) |*x| x.* = try b.signed(bits);
            try rest(b, out, order);
            // What a sample is guessed to be from those before it, with fixed weights.
            var i: usize = order;
            while (i < out.len) : (i += 1) out[i] +%= switch (order) {
                0 => 0,
                1 => out[i - 1],
                2 => 2 *% out[i - 1] -% out[i - 2],
                3 => 3 *% out[i - 1] -% 3 *% out[i - 2] +% out[i - 3],
                else => 4 *% out[i - 1] -% 6 *% out[i - 2] +% 4 *% out[i - 3] -% out[i - 4],
            };
        },
        32...63 => {
            const order = kind - 31;
            if (order > out.len) return bad;
            for (out[0..order]) |*x| x.* = try b.signed(bits);
            const exact: u32 = @intCast(try b.read(4) + 1);
            if (exact == 16) return bad;
            const shift = try b.signed(5);
            if (shift < 0) return bad;
            var weights: [32]i64 = undefined;
            for (weights[0..order]) |*w| w.* = try b.signed(exact);
            try rest(b, out, order);
            // The same with the weights that the file brings along.
            var i: usize = order;
            while (i < out.len) : (i += 1) {
                var guess: i64 = 0;
                for (weights[0..order], 1..) |w, back| guess +%= w *% out[i - back];
                out[i] +%= guess >> @intCast(shift);
            }
        },
        else => return bad,
    }
    if (spare > 0) for (out) |*x| {
        x.* <<= @intCast(spare);
    };
}
/// What is left after the guess, from `order` on.
fn rest(b: *Bits, out: []i64, order: u32) Bad!void {
    const bad = error.Bad;
    const wide: u32 = switch (try b.read(2)) {
        0 => 4,
        1 => 5,
        else => return bad,
    };
    const split: u4 = @intCast(try b.read(4));
    const each = out.len >> split;
    if (each << split != out.len or each < order) return bad;
    var i: usize = order;
    for (0..@as(usize, 1) << split) |p| {
        const end = each * (p + 1);
        const k: u32 = @intCast(try b.read(wide));
        if (k == (@as(u32, 1) << @intCast(wide)) - 1) {
            // Not packed at all.
            const plain: u32 = @intCast(try b.read(5));
            while (i < end) : (i += 1) out[i] = if (plain == 0) 0 else try b.signed(plain);
            continue;
        }
        while (i < end) : (i += 1) {
            // Small numbers are short: so many zeros, a one, and k bits. Negative ones lie between.
            const x = @as(u64, try b.zeros()) << @intCast(k) | try b.read(k);
            out[i] = @as(i64, @intCast(x >> 1)) ^ -@as(i64, @intCast(x & 1));
        }
    }
}

/// The next few frames, or none at the end.
pub fn next(f: *Flac, into: []f32) []const f32 {
    const scale = 1 / @as(f64, @floatFromInt(@as(u64, 1) << @intCast(f.bits - 1)));
    var n: usize = 0;
    while (n + f.wide <= into.len) {
        if (f.used == f.have and !f.block()) break;
        const take = @min((into.len - n) / f.wide, f.have - f.used);
        for (0..f.wide) |c| {
            const from = f.room[c * f.most + f.used ..][0..take];
            for (from, 0..) |x, i| into[n + i * f.wide + c] = @floatCast(@as(f64, @floatFromInt(x)) * scale);
        }
        f.used += take;
        n += take * f.wide;
    }
    return into[0..n];
}

/// Small files for tests, from two other programs, with every kind of block.
pub const samples = [_]struct { []const u8, []const u8 }{
    .{ "plain", @embedFile("assets/flac/plain.flac") },
    .{ "fixed", @embedFile("assets/flac/fixed.flac") },
    .{ "guessed", @embedFile("assets/flac/guessed.flac") },
    .{ "left-side", @embedFile("assets/flac/left-side.flac") },
    .{ "side-right", @embedFile("assets/flac/side-right.flac") },
    .{ "mid-side", @embedFile("assets/flac/mid-side.flac") },
    .{ "mono", @embedFile("assets/flac/mono.flac") },
    .{ "six", @embedFile("assets/flac/six.flac") },
    .{ "deep", @embedFile("assets/flac/deep.flac") },
    .{ "deepest", @embedFile("assets/flac/deepest.flac") },
    .{ "spare", @embedFile("assets/flac/spare.flac") },
    .{ "apple", @embedFile("assets/flac/apple.flac") },
    .{ "apple-deep", @embedFile("assets/flac/apple-deep.flac") },
    .{ "tagged", @embedFile("assets/flac/tagged.flac") },
};
/// Every sample of a file as whole numbers, the way its own sum is made of them.
fn sumOf(f: *Flac) struct { [16]u8, u64 } {
    var md5 = std.crypto.hash.Md5.init(.{});
    var count: u64 = 0;
    const bytes = (f.bits + 7) / 8;
    while (f.block()) {
        for (0..f.have) |i| for (0..f.wide) |c| {
            var raw: [8]u8 = undefined;
            std.mem.writeInt(i64, &raw, f.channel(c)[i], .little);
            md5.update(raw[0..bytes]);
        };
        count += f.have;
    }
    var out: [16]u8 = undefined;
    md5.final(&out);
    return .{ out, count };
}
test "files from two other programs come out with every sample as it went in" {
    for (samples) |s| {
        var f = try init(std.testing.allocator, s[1]);
        defer f.deinit();
        const sum, const count = sumOf(&f);
        errdefer std.debug.print("{s}: {d} bits, {d} channels, {d} of {d} frames\n", .{ s[0], f.bits, f.wide, count, f.frames });
        try std.testing.expect(f.frames > 0);
        try std.testing.expectEqual(f.frames, count);
        try std.testing.expectEqualSlices(u8, &f.sum, &sum);
    }
}
test "frames come out as floats in any portions, and a file ends where it is cut" {
    const alloc = std.testing.allocator;
    var whole: std.ArrayList(f32) = .empty;
    defer whole.deinit(alloc);
    var f = try init(alloc, samples[5][1]);
    var room: [4096]f32 = undefined;
    while (true) {
        const got = f.next(&room);
        if (got.len == 0) break;
        try whole.appendSlice(alloc, got);
    }
    try std.testing.expectEqual(f.frames * 2, whole.items.len);
    for (whole.items) |x| try std.testing.expect(x >= -1 and x < 1);
    f.deinit();
    // In odd portions, and with room for less than a frame at the end.
    f = try init(alloc, samples[5][1]);
    var at: usize = 0;
    for ([_]usize{ 2, 3, 14, 1000, 7, 4096, 4096, 4096, 4096, 4096, 4096 }) |n| {
        const got = f.next(room[0..n]);
        try std.testing.expect(got.len % 2 == 0);
        try std.testing.expectEqualSlices(f32, whole.items[at..][0..got.len], got);
        at += got.len;
    }
    f.deinit();
    // Half a file has its first blocks, and all of them are right.
    f = try init(alloc, samples[5][1][0 .. samples[5][1].len / 2]);
    defer f.deinit();
    at = 0;
    while (true) {
        const got = f.next(&room);
        if (got.len == 0) break;
        try std.testing.expectEqualSlices(f32, whole.items[at..][0..got.len], got);
        at += got.len;
    }
    try std.testing.expect(at >= 2000 and at < whole.items.len);
}
test "a file that is damaged is none or ends early, wherever it is cut or changed" {
    const alloc = std.testing.allocator;
    var room: [1024]f32 = undefined;
    var prng = std.Random.DefaultPrng.init(7);
    const random = prng.random();
    for (samples) |s| {
        const good = s[1];
        const bytes = try alloc.dupe(u8, good);
        defer alloc.free(bytes);
        var n: usize = 0;
        while (n < good.len) : (n += 1 + n / 16) {
            var f = init(alloc, good[0..n]) catch continue;
            defer f.deinit();
            while (f.next(&room).len > 0) {}
        }
        for (0..300) |round| {
            @memcpy(bytes, good);
            // Often in the first lines, where a change does the most.
            for (0..1 + round % 3) |_| bytes[random.uintLessThan(usize, if (round % 2 == 0) @min(bytes.len, 200) else bytes.len)] = random.int(u8);
            var f = init(alloc, bytes) catch continue;
            defer f.deinit();
            while (f.next(&room).len > 0) {}
        }
    }
    try std.testing.expectError(error.NotASound, init(alloc, "fLaC"));
    try std.testing.expectError(error.NotASound, init(alloc, "ID3\x04\x00\x00\x00\x00\x00\x7ffLaC"));
}
test "a block with the largest numbers that it can hold overflows nothing" {
    // One channel of 32 bits, with weights and leftovers that are all as large as they go.
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(std.testing.allocator);
    const a = std.testing.allocator;
    try file.appendSlice(a, "fLaC\x80\x00\x00\x22\x00\x40\x00\x40\x00\x00\x00\x00\x00\x00");
    // 48000 Hz, one channel, 32 bits, no length.
    try file.appendSlice(a, &.{ 0x0b, 0xb8, 0x01, 0xf0, 0, 0, 0, 0 });
    try file.appendSlice(a, &@as([16]u8, @splat(0)));
    const start = file.items.len;
    // 64 frames by a number of their own, depth from the head of the file.
    try file.appendSlice(a, &.{ 0xff, 0xf8, 0x60, 0x00, 0x00, 63 });
    try file.append(a, check8(file.items[start..]));
    var w = struct {
        out: *std.ArrayList(u8),
        alloc: std.mem.Allocator,
        byte: u8 = 0,
        n: u4 = 0,
        fn put(x: *@This(), value: u64, count: u32) !void {
            var i = count;
            while (i > 0) {
                i -= 1;
                x.byte = x.byte << 1 | @as(u8, @intCast(value >> @intCast(i) & 1));
                x.n += 1;
                if (x.n == 8) {
                    try x.out.append(x.alloc, x.byte);
                    x.n = 0;
                }
            }
        }
    }{ .out = &file, .alloc = a };
    // Guessed from 32 samples, with 15 bits for each weight and no shift.
    try w.put(0, 1);
    try w.put(63, 6);
    try w.put(0, 1);
    for (0..32) |_| try w.put(0x7fffffff, 32);
    try w.put(14, 4);
    try w.put(0, 5);
    for (0..32) |_| try w.put(0x3fff, 15);
    // The leftovers unpacked, with 31 bits each.
    try w.put(1, 2);
    try w.put(0, 4);
    try w.put(31, 5);
    try w.put(31, 5);
    for (0..32) |_| try w.put(0x3fffffff, 31);
    while (w.n != 0) try w.put(0, 1);
    const sum = check16(file.items[start..]);
    try file.appendSlice(a, &.{ @intCast(sum >> 8), @truncate(sum) });
    var f = try init(a, file.items);
    defer f.deinit();
    try std.testing.expect(f.block());
    try std.testing.expectEqual(64, f.have);
    try std.testing.expectEqual(0x7fffffff, f.channel(0)[31]);
    var room: [64]f32 = undefined;
    f.used = 0;
    for (f.next(&room)) |x| try std.testing.expect(std.math.isFinite(x));
    try std.testing.expect(!f.block());
}
