const std = @import("std");
pub const Audio = struct {
    rate: usize,
    channels: usize,
    data: []const i16,
    pub fn frames(s: Audio) usize {
        return s.data.len / s.channels;
    }
    pub fn rms(s: Audio, i: usize, n: usize) f64 {
        var energy: f64 = 0;
        for (s.data[i * s.channels .. (i + n) * s.channels]) |v| {
            const x: f64 = @floatFromInt(v);
            energy += x * x;
        }
        return @sqrt(energy / @as(f64, @floatFromInt(n * s.channels))) / 32768;
    }
    pub fn mono(s: Audio, i: usize) f64 {
        const j = i * s.channels;
        return (@as(f64, @floatFromInt(s.data[j])) + @as(f64, @floatFromInt(s.data[j + s.channels - 1]))) / 65536;
    }
};
fn get(comptime T: type, b: []const u8, i: usize) T {
    return std.mem.readInt(T, b[i..][0..@sizeOf(T)], .little);
}
pub fn parse(b: []const u8) !Audio {
    if (b.len < 12 or !std.mem.eql(u8, b[0..4], "RIFF") or !std.mem.eql(u8, b[8..12], "WAVE")) return error.BadWave;
    var i: usize = 12;
    var rate: usize = 0;
    var ch: usize = 0;
    while (i + 8 <= b.len) {
        const tag = b[i..][0..4];
        const n: usize = get(u32, b, i + 4);
        i += 8;
        if (n > b.len - i) return error.Truncated;
        if (std.mem.eql(u8, tag, "fmt ")) {
            if (n < 16 or get(u16, b, i) != 1 or get(u16, b, i + 14) != 16) return error.NeedPCM16;
            rate = get(u32, b, i + 4);
            ch = get(u16, b, i + 2);
            if (ch < 1 or ch > 2 or rate < 8000 or rate > 96000) return error.UnsupportedFormat;
        }
        if (std.mem.eql(u8, tag, "data")) {
            if (ch == 0 or n == 0 or n % (2 * ch) != 0 or @intFromPtr(b.ptr) % 2 != 0) return error.InvalidFrames;
            return .{ .rate = rate, .channels = ch, .data = std.mem.bytesAsSlice(i16, @as([]align(2) const u8, @alignCast(b[i..][0..n]))) };
        }
        i += n + n % 2;
    }
    return error.MissingData;
}
pub fn write(io: std.Io, path: []const u8, s: Audio) !void {
    if (s.channels < 1 or s.channels > 2 or s.rate < 8000 or s.rate > 96000 or s.data.len == 0 or s.data.len % s.channels != 0) return error.UnsupportedFormat;
    const bytes = std.mem.sliceAsBytes(s.data);
    if (bytes.len > 4294967259) return error.TooLarge;
    const f = try std.Io.Dir.cwd().createFile(io, path, .{ .exclusive = true });
    defer f.close(io);
    errdefer std.Io.Dir.cwd().deleteFile(io, path) catch {};
    var buffer: [4096]u8 = undefined;
    var writer = f.writerStreaming(io, &buffer);
    const w = &writer.interface;
    try w.writeAll("RIFF");
    try w.writeInt(u32, @intCast(bytes.len + 36), .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, 16, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u16, @intCast(s.channels), .little);
    try w.writeInt(u32, @intCast(s.rate), .little);
    try w.writeInt(u32, @intCast(s.rate * s.channels * 2), .little);
    try w.writeInt(u16, @intCast(s.channels * 2), .little);
    try w.writeInt(u16, 16, .little);
    try w.writeAll("data");
    try w.writeInt(u32, @intCast(bytes.len), .little);
    try w.writeAll(bytes);
    try w.flush();
}
