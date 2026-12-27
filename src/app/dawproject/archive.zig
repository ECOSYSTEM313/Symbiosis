//! DAWproject archives. Members stay in memory on import. On export the
//! original media goes straight into the temporary ZIP, without recompression.
const std = @import("std");
const zip = std.zip;
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Crc = std.hash.Crc32;
const Names = std.StringHashMapUnmanaged(void);

pub const Entry = struct { name: []const u8, data: []const u8 };
pub const max_entries = 4096;
pub const max_name = 1024;
pub const max_xml = 32 << 20;
pub const max_member = 512 << 20;
pub const max_total = 1 << 30;

fn check(alloc: Allocator, names: *Names, total: *u64, name: []const u8, size: u64) !void {
    if (name.len == 0 or name.len > max_name or !std.unicode.utf8ValidateSlice(name)) return error.ZipBadFilename;
    for (name) |ch| if (ch < ' ' or ch == 127 or ch == '\\' or ch == ':') return error.ZipBadFilename;
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return error.ZipBadFilename;
    }
    if ((try names.getOrPut(alloc, name)).found_existing) return error.ZipDuplicateFilename;
    const limit = if (std.ascii.endsWithIgnoreCase(name, ".xml")) @as(u64, max_xml) else max_member;
    if (size > limit or size > max_total - total.*) return error.ZipTooLarge;
    total.* += size;
}

/// Use ordinary stored ZIP members with UTF-8 names. Keep only offsets and
/// CRCs until the central directory is written. The payload limits leave
/// ample room for all headers within the 32-bit ZIP fields.
pub fn write(io: Io, alloc: Allocator, path: []const u8, entries: []const Entry) !void {
    if (entries.len > max_entries) return error.ZipTooLarge;
    var names: Names = .empty;
    defer names.deinit(alloc);
    var total: u64 = 0;
    for (entries) |e| try check(alloc, &names, &total, e.name, e.data.len);

    const index = try alloc.alloc(struct { at: u32, crc: u32 }, entries.len);
    defer alloc.free(index);
    var tmp = try Io.Dir.cwd().createFileAtomic(io, path, .{ .replace = true });
    defer tmp.deinit(io);
    var buffer: [16384]u8 = undefined;
    var file = tmp.file.writer(io, &buffer);
    const out = &file.interface;
    const utf8: u16 = 1 << 11;
    const date = 33; // 1 January 1980, the first representable DOS date.
    for (entries, index) |e, *item| {
        item.* = .{ .at = @intCast(file.logicalPos()), .crc = Crc.hash(e.data) };
        try out.writeStruct(zip.LocalFileHeader{
            .signature = zip.local_file_header_sig,
            .version_needed_to_extract = 20,
            .flags = @bitCast(utf8),
            .compression_method = .store,
            .last_modification_time = 0,
            .last_modification_date = date,
            .crc32 = item.crc,
            .compressed_size = @intCast(e.data.len),
            .uncompressed_size = @intCast(e.data.len),
            .filename_len = @intCast(e.name.len),
            .extra_len = 0,
        }, .little);
        try out.writeAll(e.name);
        try out.writeAll(e.data);
    }
    const offset = file.logicalPos();
    for (entries, index) |e, item| {
        try out.writeStruct(zip.CentralDirectoryFileHeader{
            .signature = zip.central_file_header_sig,
            .version_made_by = 20,
            .version_needed_to_extract = 20,
            .flags = @bitCast(utf8),
            .compression_method = .store,
            .last_modification_time = 0,
            .last_modification_date = date,
            .crc32 = item.crc,
            .compressed_size = @intCast(e.data.len),
            .uncompressed_size = @intCast(e.data.len),
            .filename_len = @intCast(e.name.len),
            .extra_len = 0,
            .comment_len = 0,
            .disk_number = 0,
            .internal_file_attributes = 0,
            .external_file_attributes = 0,
            .local_file_header_offset = item.at,
        }, .little);
        try out.writeAll(e.name);
    }
    try out.writeStruct(zip.EndRecord{
        .signature = zip.end_record_sig,
        .disk_number = 0,
        .central_directory_disk_number = 0,
        .record_count_disk = @intCast(entries.len),
        .record_count_total = @intCast(entries.len),
        .central_directory_size = @intCast(file.logicalPos() - offset),
        .central_directory_offset = @intCast(offset),
        .comment_len = 0,
    }, .little);
    try file.end();
    try tmp.file.sync(io);
    try tmp.replace(io);
}

const Directory = struct { at: u64, size: u64, count: u64 };

fn directory(stream: *Io.File.Reader, size: u64) !Directory {
    const end = try zip.EndRecord.findFile(stream);
    if (end.disk_number != 0 or end.central_directory_disk_number != 0) return error.ZipMultiDiskUnsupported;
    if (!end.need_zip64()) {
        if (end.record_count_disk != end.record_count_total) return error.ZipMultiDiskUnsupported;
        return .{ .at = end.central_directory_offset, .size = end.central_directory_size, .count = end.record_count_total };
    }
    // Some writers use ZIP64 even for small projects. Check the locator
    // before letting the iterator seek to the extended end record.
    const tail = @as(u64, end.comment_len) + @sizeOf(zip.EndRecord) + @sizeOf(zip.EndLocator64);
    if (tail > size) return error.ZipTruncated;
    try stream.seekTo(size - tail);
    const loc = try stream.interface.takeStruct(zip.EndLocator64, .little);
    if (loc.record_file_offset >= size - tail) return error.ZipBadFileOffset;
    const it = try zip.Iterator.init(stream);
    return .{ .at = it.cd_zip_offset, .size = it.cd_size, .count = it.cd_record_count };
}

const Header = zip.CentralDirectoryFileHeader;

/// ZIP64 puts wide values for saturated fields in the extra data, in order.
fn wideFields(in: *Io.Reader, h: *Header) !void {
    const wide = std.math.maxInt(u32);
    if (h.uncompressed_size != wide and h.compressed_size != wide and h.local_file_header_offset != wide) return;
    var left: usize = h.extra_len;
    while (left >= 4) {
        const kind = try in.takeInt(u16, .little);
        const len = try in.takeInt(u16, .little);
        left -= 4;
        if (len > left) return error.ZipBadExtraFieldSize;
        if (kind == 1) {
            var room: usize = len;
            for ([_]*align(1) u32{ &h.uncompressed_size, &h.compressed_size, &h.local_file_header_offset }) |field| {
                if (field.* != wide) continue;
                if (room < 8) return error.ZipBadCd64Size;
                field.* = std.math.cast(u32, try in.takeInt(u64, .little)) orelse return error.ZipTooLarge;
                room -= 8;
            }
            return;
        }
        try in.discardAll(len);
        left -= len;
    }
    return error.ZipBadCd64Size;
}

/// Read from the central directory so that data descriptors on streamed
/// archives are supported. Never interpret member names as local paths.
pub fn read(io: Io, arena: Allocator, path: []const u8) ![]const Entry {
    const file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    var buffer: [16384]u8 = undefined;
    var stream = file.reader(io, &buffer);
    const size = try stream.getSize();
    if (size > max_total + (64 << 20)) return error.ZipTooLarge;
    const cd = try directory(&stream, size);
    if (cd.count > max_entries or cd.size > 16 << 20) return error.ZipTooLarge;
    if (cd.at > size or cd.size > size - cd.at) return error.ZipTruncated;
    var names: Names = .empty;
    defer names.deinit(arena);
    const entries = try arena.alloc(Entry, @intCast(cd.count));
    var n: usize = 0;
    var total: u64 = 0;
    var cursor = cd.at;
    for (0..cd.count) |_| {
        try stream.seekTo(cursor);
        var item = try stream.interface.takeStruct(Header, .little);
        if (!std.mem.eql(u8, &item.signature, &zip.central_file_header_sig)) return error.ZipBadCdOffset;
        if (item.flags.encrypted) return error.ZipEncryptionUnsupported;
        if (item.disk_number != 0) return error.ZipMultiDiskUnsupported;
        if (item.compression_method != .store and item.compression_method != .deflate) return error.UnsupportedCompressionMethod;
        // The individual lengths fit in 16 bits, their sum may not.
        cursor += @as(u64, @sizeOf(Header)) + item.filename_len + item.extra_len + item.comment_len;
        if (cursor > cd.at + cd.size) return error.ZipCdUndersized;
        if (item.filename_len > max_name) return error.ZipBadFilename;
        const name = try arena.alloc(u8, item.filename_len);
        try stream.interface.readSliceAll(name);
        try wideFields(&stream.interface, &item);
        const folder = std.mem.endsWith(u8, name, "/");
        if (folder and item.uncompressed_size != 0) return error.ZipBadDirectorySize;
        try check(arena, &names, &total, name[0 .. name.len - @intFromBool(folder)], item.uncompressed_size);
        const data = try member(arena, &stream, cd.at, item, name);
        if (folder) continue;
        entries[n] = .{ .name = name, .data = data };
        n += 1;
    }
    if (cursor != cd.at + cd.size) return error.ZipCdOversized;
    return entries[0..n];
}

fn member(arena: Allocator, stream: *Io.File.Reader, end: u64, item: Header, name: []const u8) ![]const u8 {
    const offset: u64 = item.local_file_header_offset;
    if (offset >= end) return error.ZipBadFileOffset;
    try stream.seekTo(offset);
    const in = &stream.interface;
    const local = try in.takeStruct(zip.LocalFileHeader, .little);
    if (!std.mem.eql(u8, &local.signature, &zip.local_file_header_sig)) return error.ZipBadFileOffset;
    if (local.compression_method != item.compression_method or @as(u16, @bitCast(local.flags)) != @as(u16, @bitCast(item.flags))) return error.ZipMismatchFlags;
    if (local.filename_len != name.len or !std.mem.eql(u8, name, try in.take(name.len))) return error.ZipMismatchFilename;
    if (local.crc32 != 0 and local.crc32 != item.crc32) return error.ZipMismatchCrc32;
    if (local.compressed_size != 0 and local.compressed_size != 0xffffffff and local.compressed_size != item.compressed_size) return error.ZipMismatchCompLen;
    if (local.uncompressed_size != 0 and local.uncompressed_size != 0xffffffff and local.uncompressed_size != item.uncompressed_size) return error.ZipMismatchUncompLen;
    const start = offset + @sizeOf(zip.LocalFileHeader) + name.len + local.extra_len;
    if (start > end or item.compressed_size > end - start) return error.ZipTruncated;
    if (item.compression_method == .store and item.compressed_size != item.uncompressed_size) return error.ZipMismatchCompLen;
    try stream.seekTo(start);

    const data = try arena.alloc(u8, @intCast(item.uncompressed_size));
    switch (item.compression_method) {
        .store => try in.readSliceAll(data),
        .deflate => try inflate(in, @intCast(item.compressed_size), data),
        else => return error.UnsupportedCompressionMethod,
    }
    if (Crc.hash(data) != item.crc32) return error.ZipMismatchCrc32;
    return data;
}

/// Bound both sides independently. A deflate stream cannot consume another
/// member or silently expand beyond its declared length.
fn inflate(in: *Io.Reader, compressed: usize, data: []u8) !void {
    var buffer: [8192]u8 = undefined;
    var source = in.limited(.limited(compressed), &buffer);
    var window: [std.compress.flate.max_window_len]u8 = undefined;
    var decoder = std.compress.flate.Decompress.init(&source.interface, .raw, &window);
    try decoder.reader.readSliceAll(data);
    var extra: [1]u8 = undefined;
    if (try decoder.reader.readSliceShort(&extra) != 0) return error.ZipMismatchUncompLen;
    if (source.remaining != .nothing or source.interface.bufferedLen() != 0) return error.ZipMismatchCompLen;
}

const testing = std.testing;
test "DAWproject ZIP writes and reads filenames, empty members and binary media" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/Müsic.dawproject", .{tmp.sub_path});
    var media: [40000]u8 = undefined;
    for (&media, 0..) |*b, i| b.* = @truncate(i);
    const entries = [_]Entry{
        .{ .name = "project.xml", .data = "<Project/>" },
        .{ .name = "audio/Hi Hat 使用.wav", .data = &media },
        .{ .name = "metadata.xml", .data = "" },
    };
    try write(testing.io, testing.allocator, path, &entries);
    const decoded = try read(testing.io, a, path);
    try testing.expectEqual(entries.len, decoded.len);
    for (entries, decoded) |x, y| {
        try testing.expectEqualStrings(x.name, y.name);
        try testing.expectEqualSlices(u8, x.data, y.data);
    }
}
test "DAWproject ZIP reads deflated data descriptors from another writer and verifies CRC" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/external.dawproject", .{tmp.sub_path});
    // Python zipfile on a non-seekable stream. The local header has no sizes.
    const fixture = "504b0304140008000800000021000000000000000000000000000b00000070726f6a6563742e786d6cb30928cacf4a4d2eb1b3d187b100504b0708a5a501b80e00000013000000504b0102140314000800080000002100a5a501b80e000000130000000b000000000000000000000080010000000070726f6a6563742e786d6c504b0506000000000100010039000000470000000000";
    var bytes: [fixture.len / 2]u8 = undefined;
    _ = try std.fmt.hexToBytes(&bytes, fixture);
    try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = path, .data = &bytes });
    const entries = try read(testing.io, a, path);
    try testing.expectEqual(1, entries.len);
    try testing.expectEqualStrings("<Project></Project>", entries[0].data);
    const cd = 71;
    // The true data goes beyond the advertised size.
    bytes[cd + 24] = 18;
    try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = path, .data = &bytes });
    try testing.expectError(error.ZipMismatchUncompLen, read(testing.io, a, path));
    bytes[cd + 24] = 19;
    bytes[cd + 16] ^= 1;
    try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = path, .data = &bytes });
    try testing.expectError(error.ZipMismatchCrc32, read(testing.io, a, path));
}
test "DAWproject ZIP keeps the original on a rejected write" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/safe.dawproject", .{tmp.sub_path});
    const original = Entry{ .name = "project.xml", .data = "keep" };
    try write(testing.io, testing.allocator, path, &.{original});
    for ([_][]const u8{ "", ".", "../other", "/Users", "nested/../other", "a\\b", "d:/x", "a\x00b", "a//b" }) |bad| {
        try testing.expectError(error.ZipBadFilename, write(testing.io, testing.allocator, path, &.{.{ .name = bad, .data = "" }}));
    }
    try testing.expectError(error.ZipDuplicateFilename, write(testing.io, testing.allocator, path, &.{ original, original }));
    try testing.expectEqualStrings("keep", (try read(testing.io, a, path))[0].data);
    try write(testing.io, testing.allocator, path, &.{.{ .name = "project.xml", .data = "replacement" }});
    try testing.expectEqualStrings("replacement", (try read(testing.io, a, path))[0].data);
}

test "DAWproject ZIP validates directory lengths, filenames and announced sizes before allocating" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/check.dawproject", .{tmp.sub_path});
    const file = Entry{ .name = "project.xml", .data = "test" };
    try write(testing.io, a, path, &.{file});
    const cwd = Io.Dir.cwd();
    const original = try cwd.readFileAlloc(testing.io, path, a, .limited(256));
    const cd = @sizeOf(zip.LocalFileHeader) + file.name.len + file.data.len;
    const tail = original.len - @sizeOf(zip.EndRecord);
    // A legal member comment may span 65535 bytes even though the total
    // size of its central directory record no longer fits in a u16.
    const comment = std.math.maxInt(u16);
    const bytes = try a.alloc(u8, original.len + comment);
    @memcpy(bytes[0..tail], original[0..tail]);
    @memset(bytes[tail..][0..comment], 'x');
    @memcpy(bytes[tail + comment ..], original[tail..]);
    std.mem.writeInt(u16, bytes[cd + 32 ..][0..2], comment, .little);
    std.mem.writeInt(u32, bytes[tail + comment + 12 ..][0..4], @intCast(tail - cd + comment), .little);
    try cwd.writeFile(testing.io, .{ .sub_path = path, .data = bytes });
    try testing.expectEqualStrings(file.data, (try read(testing.io, a, path))[0].data);
    std.mem.writeInt(u32, original[cd + 24 ..][0..4], max_xml + 1, .little);
    try cwd.writeFile(testing.io, .{ .sub_path = path, .data = original });
    try testing.expectError(error.ZipTooLarge, read(testing.io, a, path));
    @memcpy(original[cd + @sizeOf(Header) ..][0..3], "../");
    try cwd.writeFile(testing.io, .{ .sub_path = path, .data = original });
    try testing.expectError(error.ZipBadFilename, read(testing.io, a, path));
}
