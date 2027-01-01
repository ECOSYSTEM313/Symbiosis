//! DeepMind 12/12D edit buffer only. See the manual §19.2.4 and
//! Docs/DEEPMIND_12.md for the two protocol revisions. Both models share
//! the same family ID, so the caller must also match the input port.
const std = @import("std");

pub const legacy_size = 8 + 278 + 1; // v6 as printed
pub const size = 8 + 280 + 1; // v7, 245 raw bytes
const header = [_]u8{ 0xf0, 0, 0x20, 0x32, 0x20 };

/// The front panel shows IDs 1–16. The wire uses 0–15.
pub fn request(device_id: u4) [8]u8 {
    return header ++ [_]u8{ device_id, 0x03, 0xf7 };
}

/// Return the common program bytes indexed by NRPN number. The v7 tail
/// has three additional parameters beyond this shared range.
pub fn read(bytes: []const u8, device_id: u4) ?[242]u8 {
    if (bytes.len != size and bytes.len != legacy_size) return null;
    if (!std.mem.startsWith(u8, bytes, &header) or bytes[5] != device_id or
        bytes[6] != 0x04 or bytes[bytes.len - 1] != 0xf7) return null;
    const payload = bytes[8 .. bytes.len - 1];
    for (payload) |byte| if (byte >= 0x80) return null;
    switch (bytes[7]) {
        // 34 full groups and four bytes leave three unused flags and a pad.
        6 => if (bytes.len != legacy_size or payload[272] & 0x70 != 0 or payload[277] != 0) return null,
        7 => if (bytes.len != size) return null,
        else => return null,
    }
    var raw: [242]u8 = undefined;
    for (&raw, 0..) |*value, i| {
        const first = i / 7 * 8;
        const n = i % 7;
        const high = (payload[first] >> @as(u3, @intCast(n))) & 1;
        value.* = payload[first + 1 + n] | (high << 7);
    }
    return raw;
}

test "DeepMind edit request and v7 reply use the selected ID and LSB-first high bits" {
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0, 0x20, 0x32, 0x20, 15, 3, 0xf7 }, &request(15));
    var frame = [_]u8{ 0xf0, 0, 0x20, 0x32, 0x20, 15, 4, 7 } ++ @as([280]u8, @splat(0)) ++ [_]u8{0xf7};
    frame[8..16].* = .{ 0b1000011, 0, 127, 2, 3, 4, 5, 6 };
    frame[16] = 1;
    frame[48] = 1 << 4;
    frame[53] = 35; // NRPN 39, cutoff
    frame[280..288].* = .{ 0x78, 0, 0, 0, 1, 42, 43, 44 };
    const raw = read(&frame, 15).?;
    try std.testing.expectEqualSlices(u8, &.{ 128, 255, 2, 3, 4, 5, 134, 128 }, raw[0..8]);
    try std.testing.expectEqual(163, raw[39]);
    try std.testing.expectEqual(129, raw[241]);
    try std.testing.expect(read(&frame, 0) == null);
}

test "DeepMind rejects malformed, unrelated and mismatched edit replies" {
    var frame = [_]u8{ 0xf0, 0, 0x20, 0x32, 0x20, 0, 4, 6 } ++ @as([278]u8, @splat(0)) ++ [_]u8{0xf7};
    frame[280] = 8;
    frame[284] = 127;
    try std.testing.expectEqual(255, read(&frame, 0).?[241]);
    for (0..legacy_size) |n| try std.testing.expect(read(frame[0..n], 0) == null);
    for ([_]usize{ 0, 2, 4, 5, 6, 7, 7, 8, 280, 285, 286 }, [_]u8{ 0, 0, 0x21, 0x7f, 2, 7, 8, 0x80, 0x10, 1, 0 }) |i, bad| {
        var invalid = frame;
        invalid[i] = bad;
        try std.testing.expect(read(&invalid, 0) == null);
    }
    try std.testing.expect(read(&(frame ++ [_]u8{ 0, 0xf7 }), 0) == null);
}
