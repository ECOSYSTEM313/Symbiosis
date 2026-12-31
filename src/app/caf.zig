//! Finds the sound in Core Audio files (CAF): numbers as they are, µ-law, A-law, and the
//! packets of Apple Lossless. AU files are here as well, for they only have a short head.
const std = @import("std");
const Wave = @import("wave.zig");
const Packet = @import("alac.zig").Packet;
const no = error.NotASound;

pub const Found = union(enum) {
    wave: Wave,
    /// The caller owns the packets.
    alac: struct { cookie: []const u8, packets: []Packet },
};
/// The name of how it is packed, without looking further.
pub fn codec(file: []const u8) ?[4]u8 {
    return if (file.len >= 32 and std.mem.eql(u8, file[0..4], "caff") and std.mem.eql(u8, file[8..12], "desc")) file[28..32].* else null;
}
/// The file has to stay as long as what this gives.
pub fn from(alloc: std.mem.Allocator, file: []const u8) error{ NotASound, OutOfMemory }!Found {
    if (file.len < 8 or !std.mem.eql(u8, file[0..4], "caff")) return no;
    var about: ?[]const u8 = null;
    var cookie: []const u8 = "";
    var table: ?[]const u8 = null;
    var sound: ?[]const u8 = null;
    var at: usize = 8;
    while (file.len - at >= 12) {
        const name = file[at..][0..4];
        const said = std.mem.readInt(i64, file[at + 4 ..][0..8], .big);
        const body = file[at + 12 ..];
        const is_sound = std.mem.eql(u8, name, "data");
        // Only the last part may leave out how long it is.
        if (said < 0 and !(is_sound and said == -1)) return no;
        const n: usize = if (said < 0) body.len else @intCast(@min(@as(u64, @intCast(said)), body.len));
        const part = body[0..n];
        if (is_sound) {
            // How often it was edited stands in front.
            if (part.len < 4) return no;
            sound = part[4..];
        } else if (std.mem.eql(u8, name, "desc")) {
            if (part.len < 32) return no;
            about = part;
        } else if (std.mem.eql(u8, name, "kuki")) {
            cookie = part;
        } else if (std.mem.eql(u8, name, "pakt")) table = part;
        at += 12 + n;
    }
    const d = about orelse return no;
    const data = sound orelse return no;
    const rate: f64 = @bitCast(std.mem.readInt(u64, d[0..8], .big));
    const flags = std.mem.readInt(u32, d[12..16], .big);
    const packet = std.mem.readInt(u32, d[16..20], .big);
    const wide = std.mem.readInt(u32, d[24..28], .big);
    const bits = std.mem.readInt(u32, d[28..32], .big);
    if (!std.math.isFinite(rate) or wide == 0 or wide > 32) return no;
    const how = d[8..12];
    if (std.mem.eql(u8, how, "alac")) return .{ .alac = .{ .cookie = cookie, .packets = try packets(alloc, file, data, table orelse return no) } };
    const kind: Wave.Kind = if (std.mem.eql(u8, how, "ulaw")) .ulaw else if (std.mem.eql(u8, how, "alaw")) .alaw else if (!std.mem.eql(u8, how, "lpcm")) return no else if (flags & 1 != 0) switch (bits) {
        32 => .f32,
        64 => .f64,
        else => return no,
    } else switch (bits) {
        8 => .i8,
        16 => .i16,
        24 => .i24,
        32 => .i32,
        else => return no,
    };
    const frame = Wave.size(kind) * wide;
    if (packet != frame) return no;
    return .{ .wave = .{ .rate = rate, .wide = wide, .kind = kind, .big = flags & 2 == 0, .data = data[0 .. data.len - data.len % frame] } };
}
/// The sizes stand there with seven bits in each byte, one after the other.
fn packets(alloc: std.mem.Allocator, file: []const u8, data: []const u8, table: []const u8) error{ NotASound, OutOfMemory }![]Packet {
    if (table.len < 24) return no;
    const count = std.mem.readInt(u64, table[0..8], .big);
    if (count > table.len - 24) return no;
    var all: std.ArrayList(Packet) = .empty;
    errdefer all.deinit(alloc);
    try all.ensureTotalCapacity(alloc, @intCast(count));
    const front = @intFromPtr(data.ptr) - @intFromPtr(file.ptr);
    var at: usize = 0;
    var i: usize = 24;
    while (all.items.len < count) {
        var n: u32 = 0;
        while (true) {
            if (i == table.len or n >> 25 != 0) return no;
            const x = table[i];
            i += 1;
            n = n << 7 | (x & 0x7f);
            if (x < 0x80) break;
        }
        if (n > data.len - at) break;
        all.appendAssumeCapacity(.{ .at = front + at, .len = n });
        at += n;
    }
    return all.toOwnedSlice(alloc);
}

/// An AU file, from Sun and NeXT.
pub fn sun(file: []const u8) error{NotASound}!Wave {
    if (file.len < 24 or !std.mem.eql(u8, file[0..4], ".snd")) return no;
    const front = std.mem.readInt(u32, file[4..8], .big);
    const said = std.mem.readInt(u32, file[8..12], .big);
    const kind: Wave.Kind = switch (std.mem.readInt(u32, file[12..16], .big)) {
        1 => .ulaw,
        2 => .i8,
        3 => .i16,
        4 => .i24,
        5 => .i32,
        6 => .f32,
        7 => .f64,
        27 => .alaw,
        else => return no,
    };
    const wide = std.mem.readInt(u32, file[20..24], .big);
    if (front < 24 or front > file.len or wide == 0 or wide > 32) return no;
    const body = file[front..];
    // Whoever wrote it to a pipe did not know how long it gets.
    const n = if (said == 0xffffffff) body.len else @min(said, body.len);
    return .{ .rate = @floatFromInt(std.mem.readInt(u32, file[16..20], .big)), .wide = wide, .kind = kind, .big = true, .data = body[0 .. n - n % (Wave.size(kind) * wide)] };
}
