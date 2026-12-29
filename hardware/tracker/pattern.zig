//! Read-only Tracker Community Edition pattern inspector. Byte offsets are
//! explicit. Nothing is cast to a firmware C++ object or executed.
const std = @import("std");
const max_bytes = 16_432;
const usage =
    \\symbiosis-pattern inspect FILE.mtp
    \\symbiosis-pattern check FILE.mtp [FILE.mtp ...]
    \\symbiosis-pattern tsv FILE.mtp NEW.tsv
    \\A zero or omitted legacy CRC is reported separately from a mismatch.
    \\
;

const Pattern = struct {
    bytes: []const u8,
    version: u8,
    tracks: usize,
    width: usize,
    crc: enum { verified, zero, omitted },

    fn parse(bytes: []const u8) !Pattern {
        if (bytes.len < 28 or bytes.len > max_bytes) return error.BadPatternLength;
        if (!std.mem.eql(u8, bytes[0..2], "KS") and !std.mem.eql(u8, bytes[0..2], "PM")) return error.WrongSignature;
        if (std.mem.readInt(u16, bytes[2..4], .little) != 2) return error.WrongFileType;
        const version = bytes[8];
        if (version < 1 or version > 6) return error.UnknownVersion;
        for (bytes[9..12]) |b| if (b != version) return error.ConflictingVersions;
        const size: usize = std.mem.readInt(u16, bytes[12..14], .little);
        const width: usize = if (version == 6) 8 else 6;
        const count = for ([_]usize{ 8, 12, 16 }) |tracks| {
            if (size == 32 + tracks * (128 * width + 1)) break tracks;
        } else return error.BadDeclaredLength;
        var p = Pattern{ .bytes = bytes, .version = version, .tracks = count, .width = width, .crc = .omitted };
        // Firmware's resolveLayout also accepts legacy patterns without the
        // checksum trailer. The header always counts those four bytes.
        if (bytes.len == size) {
            const payload = bytes[0 .. size - 4];
            const check = std.mem.readInt(u32, bytes[size - 4 ..][0..4], .little);
            if (check != 0 and check != std.hash.Crc32.hash(payload)) return error.BadPatternChecksum;
            p.crc = if (check == 0) .zero else .verified;
        } else if (version == 6 or bytes.len + 4 != size) return error.BadPatternLength;
        for (0..count) |i| if (p.steps(i) > 128) return error.InvalidTrackLength;
        return p;
    }
    fn base(p: Pattern, i: usize) usize {
        return 28 + i * (1 + 128 * p.width);
    }
    fn steps(p: Pattern, i: usize) usize {
        return @as(usize, p.bytes[p.base(i)]) + 1;
    }
    fn cell(p: Pattern, i: usize, j: usize) []const u8 {
        return p.bytes[p.base(i) + 1 + j * p.width ..][0..p.width];
    }
    fn report(p: Pattern, w: *std.Io.Writer, details: bool) !void {
        try w.print("v{d}  {d} tracks  {d}-byte steps  CRC {t}\n", .{ p.version, p.tracks, p.width, p.crc });
        if (!details) return;
        try w.writeAll("Track    Steps    Notes    Stops    FX cells    Hidden notes\n");
        for (0..p.tracks) |i| {
            var notes: usize = 0;
            var stops: usize = 0;
            var fx: usize = 0;
            var hidden: usize = 0;
            const length = p.steps(i);
            for (0..128) |j| {
                const b = p.cell(i, j);
                const note: i8 = @bitCast(b[0]);
                if (j >= length) {
                    hidden += @intFromBool(note >= 0);
                    continue;
                }
                notes += @intFromBool(note >= 0);
                stops += @intFromBool(note >= -4 and note <= -2);
                fx += @intFromBool(b[2] != 0 or b[4] != 0);
            }
            try w.print("{d:>5}    {d:>5}    {d:>5}    {d:>5}    {d:>8}    {d:>12}\n", .{ i + 1, length, notes, stops, fx, hidden });
        }
    }
    fn table(p: Pattern, w: *std.Io.Writer) !void {
        try w.writeAll("track\tstep\tactive\tnote\tinstrument\tfx1\tvalue1\tfx2\tvalue2\tvolume\tmicromove\n");
        for (0..p.tracks) |i| for (0..128) |j| {
            const b = p.cell(i, j);
            const note: i8 = @bitCast(b[0]);
            try w.print("{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t", .{ i + 1, j + 1, @intFromBool(j < p.steps(i)), note, b[1], b[2], b[3], b[4], b[5] });
            if (b.len == 8) try w.print("{d}\t{d}\n", .{ @as(i8, @bitCast(b[6])), @as(i8, @bitCast(b[7])) }) else try w.writeAll("\t\n");
        };
    }
};

fn process(io: std.Io, a: std.mem.Allocator, file: []const u8, details: bool, tsv: ?[]const u8, w: *std.Io.Writer) !void {
    const cwd = std.Io.Dir.cwd();
    const data = try cwd.readFileAlloc(io, file, a, .limited(max_bytes + 1));
    defer a.free(data);
    const p = try Pattern.parse(data);
    try p.report(w, details);
    if (tsv) |name| {
        if (!std.ascii.endsWithIgnoreCase(name, ".tsv")) return error.ExpectedTsvFile;
        var table: std.Io.Writer.Allocating = .init(a);
        defer table.deinit();
        try p.table(&table.writer);
        const out = try cwd.createFile(io, name, .{ .exclusive = true });
        errdefer cwd.deleteFile(io, name) catch {};
        defer out.close(io);
        try out.writeStreamingAll(io, table.written());
        try out.sync(io);
    }
}
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len <= 1 or std.mem.eql(u8, args[1], "--help")) return std.debug.print("{s}", .{usage});
    const cmd = std.meta.stringToEnum(enum { inspect, check, tsv }, args[1]);
    if (cmd == null or args.len < 3 or (cmd == .inspect and args.len != 3) or (cmd == .tsv and args.len != 4)) {
        std.debug.print("{s}", .{usage});
        std.process.exit(2);
    }
    var buf: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writer(init.io, &buf);
    const w = &out.interface;
    var failed = false;
    for (args[2..if (cmd == .tsv) @as(usize, 3) else args.len]) |path| {
        try w.print("{s}  ", .{path});
        process(init.io, std.heap.page_allocator, path, cmd == .inspect, if (cmd == .tsv) args[3] else null, w) catch |err| {
            failed = true;
            try w.print("ERROR {t}\n", .{err});
        };
    }
    try w.flush();
    if (failed) std.process.exit(1);
}

fn fixture(buf: *[max_bytes]u8, version: u8, tracks: usize) []u8 {
    const width: usize = if (version == 6) 8 else 6;
    const size = 32 + tracks * (1 + 128 * width);
    @memset(buf, 0);
    @memcpy(buf[0..2], "KS");
    buf[2] = 2;
    @memset(buf[8..12], version);
    std.mem.writeInt(u16, buf[12..14], @intCast(size), .little);
    for (0..tracks) |i| {
        const start = 28 + i * (1 + 128 * width);
        buf[start] = 127;
        for (0..128) |j| buf[start + 1 + j * width] = 255;
    }
    return buf[0..size];
}
const t = std.testing;
test "six layouts, zero CRC, omitted legacy trailer, exact lengths and offsets" {
    var buf: [max_bytes]u8 = undefined;
    for ([_]u8{ 1, 2, 3, 4, 5, 6 }) |version| for ([_]usize{ 8, 12, 16 }) |count| {
        const b = fixture(&buf, version, count);
        const p = try Pattern.parse(b);
        try t.expect(p.tracks == count and p.steps(count - 1) == 128 and p.crc == .zero);
        try t.expectEqual(255, p.cell(count - 1, 127)[0]);
        if (version != 6) try t.expect((try Pattern.parse(b[0 .. b.len - 4])).crc == .omitted) else try t.expectError(error.BadPatternLength, Pattern.parse(b[0 .. b.len - 4]));
        for (0..b.len) |length| {
            if (version != 6 and length == b.len - 4) continue;
            if (Pattern.parse(b[0..length])) |_| return error.AcceptedTruncation else |_| {}
        }
    };
}
test "validation rejects damaged headers, lengths and checksums" {
    var buf: [max_bytes]u8 = undefined;
    const b = fixture(&buf, 6, 16);
    b[0] = 'X';
    try t.expectError(error.WrongSignature, Pattern.parse(b));
    @memcpy(b[0..2], "PM");
    b[2] = 1;
    try t.expectError(error.WrongFileType, Pattern.parse(b));
    b[2] = 2;
    b[9] = 5;
    try t.expectError(error.ConflictingVersions, Pattern.parse(b));
    b[9] = 6;
    b[12] ^= 1;
    try t.expectError(error.BadDeclaredLength, Pattern.parse(b));
    b[12] ^= 1;
    b[28] = 128;
    try t.expectError(error.InvalidTrackLength, Pattern.parse(b));
    b[28] = 127;
    std.mem.writeInt(u32, b[max_bytes - 4 ..][0..4], std.hash.Crc32.hash(b[0 .. max_bytes - 4]), .little);
    try t.expect((try Pattern.parse(b)).crc == .verified);
    b[72] ^= 1;
    try t.expectError(error.BadPatternChecksum, Pattern.parse(b));
}
test "table preserves note zero, cut codes, effect order and hidden rows" {
    var buf: [max_bytes]u8 = undefined;
    const b = fixture(&buf, 6, 8);
    b[28] = 0;
    @memcpy(b[29..37], &[_]u8{ 0, 17, 21, 9, 3, 38, 255, 88 });
    b[37] = 253;
    var out: std.Io.Writer.Allocating = .init(t.allocator);
    defer out.deinit();
    try (try Pattern.parse(b)).table(&out.writer);
    try t.expect(std.mem.find(u8, out.written(), "1\t1\t1\t0\t17\t21\t9\t3\t38\t-1\t88\n1\t2\t0\t-3\t") != null);
    try t.expectEqual(1025, std.mem.count(u8, out.written(), "\n"));
}
