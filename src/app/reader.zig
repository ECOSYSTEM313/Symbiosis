//! Opens a sound file without the help of a system. What a file is stands in its first
//! bytes, for the end of its name may be wrong. All kinds that are read here, and the
//! names of those that are not, are in this one place.
const std = @import("std");
const Wave = @import("wave.zig");
const Aiff = @import("aiff.zig");
const Flac = @import("flac.zig");
const Alac = @import("alac.zig");
const Mp4 = @import("mp4.zig");
const Caf = @import("caf.zig");
const Mp3 = @import("mp3.zig");
const Reader = @This();

pub const Kind = enum {
    wav,
    w64,
    aiff,
    caf,
    au,
    flac,
    alac,
    mp3,
    aac,
    protected,
    vorbis,
    opus,
    ogg,
    mp4,
    wma,
    ape,
    wavpack,
    dsd,
    ac3,
    amr,
    midi,

    pub fn word(k: Kind) []const u8 {
        return switch (k) {
            .wav => "WAV",
            .w64 => "Wave64",
            .aiff => "AIFF",
            .caf => "CAF",
            .au => "AU",
            .flac => "FLAC",
            .alac => "Apple Lossless",
            .mp3 => "MP3",
            .aac => "AAC",
            .protected => "copy-protected",
            .vorbis => "Ogg Vorbis",
            .opus => "Opus",
            .ogg => "Ogg",
            .mp4 => "MP4",
            .wma => "Windows Media",
            .ape => "Monkey's Audio",
            .wavpack => "WavPack",
            .dsd => "DSD",
            .ac3 => "AC-3",
            .amr => "AMR",
            .midi => "MIDI",
        };
    }
};
fn begins(b: []const u8, with: []const u8) bool {
    return std.mem.startsWith(u8, b, with);
}
/// Behind the tag for players that some files have in front.
fn untagged(b: []const u8) []const u8 {
    if (b.len < 10 or !begins(b, "ID3")) return b;
    var n: usize = 0;
    for (b[6..10]) |x| n = n << 7 | (x & 0x7f);
    n += if (b[5] & 0x10 != 0) 20 else 10;
    return b[@min(n, b.len)..];
}
/// What a file is. Null if nobody knows it.
pub fn kindOf(file: []const u8) ?Kind {
    const b = untagged(file);
    if (b.len >= 12 and std.mem.eql(u8, b[8..12], "WAVE") and (begins(b, "RIFF") or begins(b, "RF64"))) return .wav;
    if (begins(b, &Wave.long_riff)) return .w64;
    if (b.len >= 12 and begins(b, "FORM") and begins(b[8..], "AIF")) return .aiff;
    if (begins(b, "fLaC")) return .flac;
    if (begins(b, ".snd")) return .au;
    if (begins(b, "caff")) return if (Caf.codec(b)) |c| named(c) orelse .caf else .caf;
    if (Mp4.is(b)) return if (Mp4.from(b)) |m| named(m.codec) orelse .mp4 else .mp4;
    if (begins(b, "OggS")) {
        const front = b[0..@min(b.len, 512)];
        const Sign = struct { []const u8, Kind };
        for ([_]Sign{ .{ "\x01vorbis", .vorbis }, .{ "OpusHead", .opus } }) |x| if (std.mem.indexOf(u8, front, x[0]) != null) return x[1];
        return .ogg;
    }
    const Sign = struct { []const u8, Kind };
    for ([_]Sign{ .{ "\x30\x26\xb2\x75\x8e\x66\xcf\x11", .wma }, .{ "MAC ", .ape }, .{ "wvpk", .wavpack }, .{ "DSD ", .dsd }, .{ "FRM8", .dsd }, .{ "#!AMR", .amr }, .{ "MThd", .midi }, .{ "ADIF", .aac }, .{ "\x0b\x77", .ac3 } }) |x| if (begins(b, x[0])) return x[1];
    if (b.len >= 4 and b[0] == 0xff and b[1] & 0xe0 == 0xe0) {
        // The same eleven bits begin both. AAC has no layer.
        if (b[1] & 0xf6 == 0xf0) return .aac;
        if (b[1] & 6 != 0 and b[1] & 0x18 != 8 and b[2] >> 4 != 15 and b[2] & 12 != 12) return .mp3;
    }
    // Only MP3 files are left with such a tag.
    return if (begins(file, "ID3")) .mp3 else null;
}
fn named(c: [4]u8) ?Kind {
    const Name = struct { *const [4]u8, Kind };
    for ([_]Name{ .{ "alac", .alac }, .{ "mp4a", .aac }, .{ "aac ", .aac }, .{ "aach", .aac }, .{ "drms", .protected }, .{ "enca", .protected }, .{ "Opus", .opus }, .{ "opus", .opus }, .{ "fLaC", .flac }, .{ ".mp3", .mp3 }, .{ "ac-3", .ac3 }, .{ "samr", .amr } }) |x| if (std.mem.eql(u8, &c, x[0])) return x[1];
    return null;
}
/// Ends of names whose files can be read here. An M4A may still have AAC in it.
pub const kinds = [_][]const u8{ "wav", "rf64", "w64", "aif", "aiff", "aifc", "flac", "caf", "au", "snd", "m4a", "mp4", "mp3" };

alloc: std.mem.Allocator,
bytes: []const u8,
how: *How,
rate: f64,
wide: u32,
const How = union(enum) { wave: Wave, flac: Flac, alac: Alac, mp3: Mp3 };

/// Takes the bytes over, even if it fails.
pub fn from(alloc: std.mem.Allocator, bytes: []const u8) error{ NotASound, OutOfMemory }!Reader {
    errdefer alloc.free(bytes);
    const how = try alloc.create(How);
    errdefer alloc.destroy(how);
    how.* = try begin(alloc, bytes);
    return switch (how.*) {
        inline else => |*x| .{ .alloc = alloc, .bytes = bytes, .how = how, .rate = x.rate, .wide = x.wide },
    };
}
fn begin(alloc: std.mem.Allocator, bytes: []const u8) error{ NotASound, OutOfMemory }!How {
    if (begins(bytes, "caff")) return switch (try Caf.from(alloc, bytes)) {
        .wave => |w| .{ .wave = w },
        .alac => |x| .{ .alac = try .init(alloc, bytes, x.cookie, x.packets) },
    };
    return switch (kindOf(bytes) orelse return error.NotASound) {
        .wav => .{ .wave = try Wave.from(bytes) },
        .w64 => .{ .wave = try Wave.sonic(bytes) },
        .aiff => .{ .wave = try Aiff.from(bytes) },
        .au => .{ .wave = try Caf.sun(bytes) },
        .flac => .{ .flac = try Flac.init(alloc, bytes) },
        .alac => {
            const m = Mp4.from(bytes) orelse return error.NotASound;
            const cookie = m.cookie() orelse return error.NotASound;
            return .{ .alac = try .init(alloc, bytes, cookie, try m.packets(alloc, bytes)) };
        },
        // MP3 packets inside of an MP4 file are not taken apart here.
        .mp3 => if (Mp4.is(bytes)) error.NotASound else .{ .mp3 = try Mp3.init(bytes) },
        else => error.NotASound,
    };
}
pub fn open(path: []const u8) error{NotASound}!Reader {
    const alloc = std.heap.smp_allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .unlimited) catch return error.NotASound;
    return from(alloc, bytes) catch error.NotASound;
}
pub fn close(r: Reader) void {
    switch (r.how.*) {
        .wave => {},
        inline else => |*x| x.deinit(),
    }
    r.alloc.destroy(r.how);
    r.alloc.free(r.bytes);
}
/// The next few frames, or none at the end.
pub fn next(r: Reader, part: []f32) error{NotASound}![]const f32 {
    return switch (r.how.*) {
        inline else => |*x| x.next(part),
    };
}
/// What a file on the disk is, for whoever has to say why it is silent.
pub fn look(alloc: std.mem.Allocator, io: std.Io, path: []const u8) ?Kind {
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .unlimited) catch return null;
    defer alloc.free(bytes);
    return kindOf(bytes);
}

test {
    _ = @import("reader_tests.zig");
    _ = @import("mp3_tests.zig");
}
