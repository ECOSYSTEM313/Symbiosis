//! Reads Apple Lossless sound without the help of a system: 16, 20, 24 and 32 bits, and
//! one to eight channels. The packets come from an MP4 or a CAF file, which `mp4.zig` and
//! `caf.zig` take apart. A sound that is damaged ends where the damage begins.
const std = @import("std");
const Alac = @This();

/// Where a packet lies in the file.
pub const Packet = struct { at: usize, len: usize };
const Bad = error{Bad};

alloc: std.mem.Allocator,
rate: f64,
wide: u32,
bits: u32,
about: About,
file: []const u8,
packets: []const Packet,
turn: usize = 0,
/// One packet, channel after channel, and room for two channels on their way.
room: []i32,
raw: []i32,
low: []u32,
have: usize = 0,
used: usize = 0,

/// What stands before the sound, once for all packets.
pub const About = struct {
    frames: u32,
    bits: u8,
    /// How fast the guess of the size of the next number follows, where it begins, and
    /// the most bits it can ask for.
    pace: u8,
    begin: u8,
    limit: u8,
    wide: u8,
    rate: u32,

    pub fn from(bytes: []const u8) ?About {
        var b = bytes;
        // Older files wrap it up twice.
        if (b.len >= 48 and std.mem.eql(u8, b[4..8], "frma")) b = b[24..];
        if (b.len < 24) return null;
        const a = About{
            .frames = std.mem.readInt(u32, b[0..4], .big),
            .bits = b[5],
            .pace = b[6],
            .begin = b[7],
            .limit = b[8],
            .wide = b[9],
            .rate = std.mem.readInt(u32, b[20..24], .big),
        };
        if (b[4] != 0 or a.frames == 0 or a.frames > 1 << 16 or a.wide == 0 or a.wide > 8 or a.rate == 0) return null;
        if (a.limit == 0 or a.limit > 24) return null;
        return switch (a.bits) {
            16, 20, 24, 32 => a,
            else => null,
        };
    }
};

/// The file and the packets have to stay as long as this does. Takes the packets over,
/// even if it fails.
pub fn init(alloc: std.mem.Allocator, file: []const u8, cookie: []const u8, packets: []const Packet) error{ NotASound, OutOfMemory }!Alac {
    errdefer alloc.free(packets);
    const about = About.from(cookie) orelse return error.NotASound;
    const n: usize = about.frames;
    const room = try alloc.alloc(i32, n * about.wide);
    errdefer alloc.free(room);
    const raw = try alloc.alloc(i32, n * 2);
    errdefer alloc.free(raw);
    const low = try alloc.alloc(u32, n * 2);
    return .{ .alloc = alloc, .rate = @floatFromInt(about.rate), .wide = about.wide, .bits = about.bits, .about = about, .file = file, .packets = packets, .room = room, .raw = raw, .low = low };
}
pub fn deinit(a: *Alac) void {
    a.alloc.free(a.packets);
    a.alloc.free(a.room);
    a.alloc.free(a.raw);
    a.alloc.free(a.low);
    a.* = undefined;
}
/// The next few frames, or none at the end.
pub fn next(a: *Alac, into: []f32) []const f32 {
    const scale = 1 / @as(f64, @floatFromInt(@as(u64, 1) << @intCast(a.bits - 1)));
    var n: usize = 0;
    while (n + a.wide <= into.len) {
        if (a.used == a.have and !a.block()) break;
        const take = @min((into.len - n) / a.wide, a.have - a.used);
        for (0..a.wide) |c| for (a.channel(c)[a.used..][0..take], 0..) |x, i| {
            into[n + i * a.wide + c] = @floatCast(@as(f64, @floatFromInt(x)) * scale);
        };
        a.used += take;
        n += take * a.wide;
    }
    return into[0..n];
}
/// One channel of the packet that was read last.
pub fn channel(a: *const Alac, c: usize) []const i32 {
    return a.room[c * a.about.frames ..][0..a.have];
}
/// Reads the next packet. False at the end, and where the file is damaged.
pub fn block(a: *Alac) bool {
    a.used = 0;
    a.have = 0;
    if (a.turn == a.packets.len) return false;
    const p = a.packets[a.turn];
    const n = a.packet(a.file[p.at..][0..p.len]) catch 0;
    a.turn = if (n == 0) a.packets.len else a.turn + 1;
    a.have = n;
    return n > 0;
}

/// Reads bits from the left end of each byte.
const Bits = struct {
    data: []const u8,
    at: usize = 0,

    /// The next 32 of them. Zeros stand behind the end.
    fn peek(b: *const Bits) u32 {
        const first = b.at >> 3;
        var x: u64 = 0;
        if (first + 8 <= b.data.len) {
            x = std.mem.readInt(u64, b.data[first..][0..8], .big);
        } else for (0..5) |i| {
            x |= @as(u64, if (first + i < b.data.len) b.data[first + i] else 0) << @intCast(56 - 8 * i);
        }
        return @truncate(x << @intCast(b.at & 7) >> 32);
    }
    fn skip(b: *Bits, n: usize) Bad!void {
        if (n > b.data.len * 8 - b.at) return error.Bad;
        b.at += n;
    }
    fn read(b: *Bits, n: u6) Bad!u32 {
        if (n == 0) return 0;
        const x = b.peek() >> @intCast(32 - n);
        try b.skip(n);
        return x;
    }
    fn signed(b: *Bits, n: u6) Bad!i32 {
        return extend(@bitCast(try b.read(n)), n);
    }
    /// A number that is likely to be about `1 << k`. If it is far larger, it stands there
    /// as it is, with `plain` bits.
    fn number(b: *Bits, k: u5, times: u32, plain: u6) Bad!u32 {
        const x = b.peek();
        const ones = @clz(~x);
        if (ones >= 9) {
            try b.skip(9);
            return b.read(plain);
        }
        const rest = if (k == 0) 0 else x << @intCast(ones + 1) >> @intCast(32 - @as(u6, k));
        // The smallest two share a word that is one bit shorter.
        const short = rest < 2;
        try b.skip(ones + 1 + @as(usize, k) - @intFromBool(short and k > 0));
        return ones * times + if (short) 0 else rest - 1;
    }
};
/// Repeats the sign of a number that has only so many bits.
fn extend(x: i32, bits: u6) i32 {
    const up: u5 = @intCast(32 - bits);
    return x << up >> up;
}

/// All channels of one packet. Gives the number of its frames.
fn packet(a: *Alac, data: []const u8) Bad!usize {
    var b = Bits{ .data = data };
    var done: usize = 0;
    var frames: ?usize = null;
    while (true) switch (try b.read(3)) {
        // One channel, two of them, and one for the lows.
        0, 1, 3 => |tag| {
            const both: usize = if (tag == 1) 2 else 1;
            if (done + both > a.wide) return error.Bad;
            const n = try a.element(&b, done, both);
            if (frames) |x| if (x != n) return error.Bad;
            frames = n;
            done += both;
        },
        // Something of whoever made it, and what fills it up.
        4 => {
            _ = try b.read(4);
            const even = try b.read(1) != 0;
            var n = try b.read(8);
            if (n == 255) n += try b.read(8);
            if (even) b.at = std.mem.alignForward(usize, b.at, 8);
            try b.skip(8 * n);
        },
        6 => {
            var n = try b.read(4);
            if (n == 15) n += try b.read(8) -% 1;
            try b.skip(8 * @as(usize, n));
        },
        7 => break,
        else => return error.Bad,
    };
    if (done != a.wide) return error.Bad;
    return frames orelse error.Bad;
}
fn element(a: *Alac, b: *Bits, first: usize, both: usize) Bad!usize {
    _ = try b.read(4);
    if (try b.read(12) != 0) return error.Bad;
    const head = try b.read(4);
    const lower: u6 = @intCast((head >> 1 & 3) * 8);
    if (lower == 24 or lower >= a.bits) return error.Bad;
    const n: usize = if (head & 8 != 0) try b.read(32) else a.about.frames;
    if (n == 0 or n > a.about.frames) return error.Bad;
    const out = [2][]i32{ a.room[first * a.about.frames ..][0..n], a.room[(first + both - 1) * a.about.frames ..][0..n] };
    if (head & 1 != 0) {
        // Noise does not get smaller, so it stands there as it is.
        for (0..n) |i| for (out[0..both]) |x| {
            x[i] = try b.signed(@intCast(a.bits));
        };
        return n;
    }
    // The difference of two channels needs one bit more.
    const bits: u6 = @intCast(a.bits - lower + both - 1);
    if (bits > 32) return error.Bad;
    const mix_bits = try b.read(8);
    const mix = try b.signed(8);
    if (mix_bits > 31) return error.Bad;
    var how: [2]Guess = undefined;
    for (how[0..both]) |*g| {
        const x = try b.read(8);
        const y = try b.read(8);
        g.* = .{ .twice = x >> 4 != 0, .shift = @intCast(x & 15), .pace = @as(u32, a.about.pace) * (y >> 5) / 4, .count = y & 31 };
        for (g.weights[0..g.count]) |*w| w.* = @truncate(try b.signed(16));
    }
    if (lower > 0) for (0..n * both) |i| {
        a.low[i] = try b.read(lower);
    };
    for (how[0..both], 0..) |*g, c| {
        const x = a.raw[c * a.about.frames ..][0..n];
        try a.numbers(b, x, g.pace, bits);
        if (g.twice) add(x, bits);
        g.run(x, bits);
    }
    const u = a.raw[0..n];
    if (both == 1) {
        @memcpy(out[0], u);
    } else for (u, a.raw[a.about.frames..][0..n], out[0], out[1]) |x, v, *l, *r| {
        if (mix == 0) {
            l.* = x;
            r.* = v;
        } else {
            l.* = x +% v -% ((mix *% v) >> @intCast(mix_bits));
            r.* = l.* -% v;
        }
    }
    if (lower > 0) for (0..n) |i| for (out[0..both], 0..) |x, c| {
        x[i] = x[i] << @intCast(lower) | @as(i32, @bitCast(a.low[i * both + c]));
    };
    return n;
}
/// How far each sample is from its guess. The size of the last few says how the next one
/// is written, and long rows of zeros are only counted.
fn numbers(a: *const Alac, b: *Bits, out: []i32, pace: u32, bits: u6) Bad!void {
    const limit: u5 = @intCast(a.about.limit);
    var mean: u32 = a.about.begin;
    var zero: u32 = 0;
    var i: usize = 0;
    while (i < out.len) {
        const k: u5 = @intCast(@min(31 - @clz((mean >> 9) + 3), limit));
        const n = try b.number(k, (@as(u32, 1) << k) - 1, bits);
        const x = n +% zero;
        // The last bit is the sign.
        const half: i32 = @bitCast(x / 2 + (x & 1));
        out[i] = if (x & 1 != 0) -%half else half;
        i += 1;
        mean = if (n > 0xffff) 0xffff else pace *% x +% mean -% (pace *% mean >> 9);
        zero = 0;
        if (mean << 2 >= 512 or i >= out.len) continue;
        zero = 1;
        const z: u5 = @intCast(@clz(mean) - 24 + ((mean + 16) >> 6));
        const times = ((@as(u32, 1) << z) - 1) & ((@as(u32, 1) << limit) - 1);
        const row = try b.number(z, times, 16);
        if (row > out.len - i) return error.Bad;
        @memset(out[i..][0..row], 0);
        i += row;
        if (row >= 0xffff) zero = 0;
        mean = 0;
    }
}
/// Each number is the step from the one before.
fn add(x: []i32, bits: u6) void {
    for (1..x.len) |i| x[i] = extend(x[i] +% x[i - 1], bits);
}
/// Guesses each sample from those before it, and learns from how wrong that was.
const Guess = struct {
    twice: bool,
    shift: u5,
    pace: u32,
    count: u32,
    weights: [31]i16 = undefined,

    fn run(g: *Guess, x: []i32, bits: u6) void {
        const n: usize = g.count;
        if (n == 0) return;
        if (n == 31) return add(x, bits);
        add(x[0..@min(x.len, n + 1)], bits);
        const half: i32 = if (g.shift == 0) 0 else @as(i32, 1) << (g.shift - 1);
        for (@min(x.len, n + 1)..x.len) |i| {
            const base = x[i - n - 1];
            var sum: i32 = half;
            for (g.weights[0..n], 0..) |w, k| sum +%= @as(i32, w) *% (x[i - 1 - k] -% base);
            const off = x[i];
            x[i] = extend(off +% base +% (sum >> g.shift), bits);
            const way = std.math.sign(off);
            var left = off;
            var k = n;
            while (k > 0 and left != 0 and (left > 0) == (way > 0)) {
                k -= 1;
                const d = base -% x[i - 1 - k];
                const s = std.math.sign(d) * way;
                g.weights[k] -%= @intCast(s);
                left -%= @as(i32, @intCast(n - k)) *% ((s *% d) >> g.shift);
            }
        }
    }
};
