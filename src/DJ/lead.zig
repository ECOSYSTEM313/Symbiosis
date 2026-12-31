//! How much later Rekordbox counts a track than the sound that is decoded here.
//! Rekordbox keeps what a decoder of MP3 or AAC gives at the start of a file,
//! and Apple's takes it away. Every time of a stick has to move back by that.
//! The rule was measured on the drum hits of a real library: see Docs/MP3.md.
const std = @import("std");

/// The delay of the filters of Layer III, in frames.
const filters = 529;
/// What Apple takes from AAC that does not say.
const aac = 2112;

/// Seconds, from the first bytes of a file. `tag` is its ID3 tag, or empty, and
/// `sound` begins where that tag ends.
pub fn mp3(tag: []const u8, sound: []const u8) f64 {
    var i: usize = 0;
    const first = while (i + 4 <= sound.len) : (i += 1) {
        if (Frame.read(sound[i..])) |f| break f;
    } else return 0;
    const frame = sound[i..];
    var primed: u32 = smpb(tag) orelse 0;
    const said = smpb(tag) != null;
    var extra: u32 = 0;
    var at: usize = 4 + first.side;
    if (has(frame, at, "Xing") or has(frame, at, "Info")) if (frame.len >= at + 8) {
        const flags = std.mem.readInt(u32, frame[at + 4 ..][0..4], .big);
        at += 8;
        for ([_]usize{ 4, 4, 100, 4 }, 0..) |size, bit| {
            if (flags & (@as(u32, 1) << @intCast(bit)) != 0) at += size;
        }
        const lame = has(frame, at, "LAME");
        if (lame or has(frame, at, "Lame") or has(frame, at, "Lavc")) {
            if (!said and frame.len >= at + 24) primed = @as(u32, frame[at + 21]) << 4 | frame[at + 22] >> 4;
            // With a checksum that is right, Rekordbox counts this frame as sound.
            if (lame and frame.len >= at + 36 and std.mem.readInt(u16, frame[at + 34 ..][0..2], .big) == crc(frame[0 .. at + 34])) extra = first.samples;
        } else if (!said and !has(frame, at, "Lavf")) primed = 576;
    };
    return @as(f64, @floatFromInt(primed + filters + extra)) / first.rate;
}
/// Seconds for AAC in an MP4 file.
pub fn mp4(rate: f64) f64 {
    return if (rate > 0) aac / rate else 0;
}

/// How long the ID3 tag at the start of a file is, with its head.
pub fn id3(head: []const u8) usize {
    if (head.len < 10 or !std.mem.eql(u8, head[0..3], "ID3")) return 0;
    var size: usize = 0;
    for (head[6..10]) |b| size = size << 7 | (b & 0x7f);
    return size + 10 + if (head[5] & 0x10 != 0) @as(usize, 10) else 0;
}

pub const Frame = struct {
    rate: f64,
    /// The side information, which the header of Xing follows.
    side: usize,
    samples: u32,

    pub fn read(b: []const u8) ?Frame {
        if (b[0] != 0xff or b[1] & 0xe0 != 0xe0) return null;
        const version = (b[1] >> 3) & 3;
        const rate = (b[2] >> 2) & 3;
        const bits = b[2] >> 4;
        if (version == 1 or (b[1] >> 1) & 3 != 1 or rate == 3 or bits == 0 or bits == 15) return null;
        const mono = b[3] >> 6 == 3;
        const whole = ([3]f64{ 44100, 48000, 32000 })[rate];
        return if (version == 3)
            .{ .rate = whole, .side = if (mono) 17 else 32, .samples = 1152 }
        else
            .{ .rate = if (version == 2) whole / 2 else whole / 4, .side = if (mono) 9 else 17, .samples = 576 };
    }
};
pub fn has(data: []const u8, at: usize, name: []const u8) bool {
    return data.len >= at + name.len and std.mem.eql(u8, data[at..][0..name.len], name);
}
/// How many frames of sound iTunes says there are: the fourth number of its note.
pub fn smpbFrames(tag: []const u8) ?u64 {
    const at = std.mem.indexOf(u8, tag, "iTunSMPB") orelse return null;
    const rest = tag[at + 8 .. @min(tag.len, at + 8 + 96)];
    var numbers = std.mem.tokenizeAny(u8, rest, "\x00 ");
    for (0..3) |_| _ = numbers.next() orelse return null;
    const n = std.fmt.parseInt(u64, numbers.next() orelse return null, 16) catch return null;
    return if (n > 0 and n < 1 << 40) n else null;
}
/// The frames that iTunes says come before the sound: the second number of its note.
pub fn smpb(tag: []const u8) ?u32 {
    const at = std.mem.indexOf(u8, tag, "iTunSMPB") orelse return null;
    const rest = tag[at + 8 .. @min(tag.len, at + 8 + 64)];
    var numbers = std.mem.tokenizeAny(u8, rest, "\x00 ");
    _ = numbers.next() orelse return null;
    const n = std.fmt.parseInt(u32, numbers.next() orelse return null, 16) catch return null;
    return if (n <= 1 << 16) n else null;
}
/// The checksum of a LAME tag.
pub fn crc(data: []const u8) u16 {
    return std.hash.crc.@"CRC-16/ARC".hash(data);
}
