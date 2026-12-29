//! The audio callback submits interleaved float samples. Only the control
//! thread touches the filesystem. Stop the stream before finish and close.
const std = @import("std");
const builtin = @import("builtin");
const Record = @This();
const Fault = enum(u8) { none, overflow, too_large, partial, halted };
const testing = std.testing;

io: std.Io,
alloc: std.mem.Allocator,
file: std.Io.File,
/// Where the take is written. Not always the name that was asked for.
path: []u8,
rate: u32,
channels: u32,
ring: []f32,
// Monotonic sample counts. The WAV size limit is reached before either wraps.
submitted: std.atomic.Value(u32) = .init(0),
written: std.atomic.Value(u32) = .init(0),
fault: std.atomic.Value(Fault) = .init(.none),

pub fn open(io: std.Io, alloc: std.mem.Allocator, path: []const u8, rate: u32, channels: u32) !*Record {
    if (channels == 0 or channels > @import("root.zig").most_channels or rate < 8000 or rate > 768000) return error.FormatNotSupported;
    const r = try alloc.create(Record);
    errdefer alloc.destroy(r);
    // Half a second at the negotiated rate, at least two full driver blocks.
    const ring = try alloc.alloc(f32, @max(8192, rate / 2) * channels);
    errdefer alloc.free(ring);
    @memset(ring, 0);
    const dir = std.Io.Dir.cwd();
    const file, const name = try fresh(io, alloc, dir, path);
    errdefer {
        file.close(io);
        dir.deleteFile(io, name) catch {};
        alloc.free(name);
    }
    r.* = .{ .io = io, .alloc = alloc, .rate = rate, .channels = channels, .file = file, .path = name, .ring = ring };
    try r.header(0);
    return r;
}
/// A take is never written over. A player that starts again by itself, as after an
/// interface was pulled, finds the file of its last run: then the take gets the next
/// free number behind its name, "take-2.wav" after "take.wav".
fn fresh(io: std.Io, alloc: std.mem.Allocator, dir: std.Io.Dir, path: []const u8) !struct { std.Io.File, []u8 } {
    const end = std.fs.path.extension(path);
    var n: u32 = 1;
    while (true) : (n += 1) {
        const name = if (n == 1) try alloc.dupe(u8, path) else try std.fmt.allocPrint(alloc, "{s}-{d}{s}", .{ path[0 .. path.len - end.len], n, end });
        if (dir.createFile(io, name, .{ .exclusive = true })) |file| return .{ file, name } else |err| {
            alloc.free(name);
            if (err != error.PathAlreadyExists or n == most_takes) return err;
        }
    }
}
const most_takes = 9999;

fn front(r: *const Record) u32 {
    return if (r.channels > 2) 80 else 58;
}
fn limit(r: *const Record) u32 {
    return (std.math.maxInt(u32) - r.front()) / 4;
}

/// Producer only. Accept a whole callback or stop at the previous boundary.
/// A full queue must never overwrite audio the consumer is still writing.
pub fn submit(r: *Record, samples: []const f32) void {
    if (samples.len == 0 or r.fault.load(.monotonic) != .none) return;
    const end = r.submitted.load(.monotonic);
    if (samples.len % r.channels != 0) return r.fault.store(.partial, .release);
    if (samples.len > r.limit() - end) return r.fault.store(.too_large, .release);
    const used = end - r.written.load(.acquire);
    if (samples.len > r.ring.len - used) return r.fault.store(.overflow, .release);
    const at = end % r.ring.len;
    const n = @min(samples.len, r.ring.len - at);
    copy(r.ring[at..][0..n], samples[0..n]);
    copy(r.ring[0 .. samples.len - n], samples[n..]);
    r.submitted.store(end + @as(u32, @intCast(samples.len)), .release);
}
fn copy(dst: []f32, src: []const f32) void {
    if (builtin.cpu.arch.endian() == .little) return @memcpy(dst, src);
    for (dst, src) |*to, x| to.* = @bitCast(@byteSwap(@as(u32, @bitCast(x))));
}

/// Commit up to a single snapshot, even while the producer is still running.
/// The header always points at the last fully written batch. A queue failure
/// is reported only after the preceding good samples have been saved.
pub fn drain(r: *Record) !void {
    const fault = r.fault.load(.acquire);
    const end = r.submitted.load(.acquire);
    const start = r.written.load(.monotonic);
    const count = end - start;
    if (count > 0) {
        const at = start % r.ring.len;
        const n = @min(count, r.ring.len - at);
        const offset = r.front() + start * 4;
        try r.file.writePositionalAll(r.io, std.mem.sliceAsBytes(r.ring[at..][0..n]), offset);
        if (n < count) try r.file.writePositionalAll(r.io, std.mem.sliceAsBytes(r.ring[0 .. count - n]), offset + 4 * n);
        try r.header(end);
        r.written.store(end, .release);
    }
    switch (fault) {
        .none => {},
        .overflow => return error.InputRecordingOverflow,
        .too_large => return error.InputRecordingTooLarge,
        .partial => return error.IncompleteInputFrame,
        .halted => return error.InputRecordingHalted,
    }
}
/// Control thread: nothing more is taken, as when the disk is full. What is written
/// stays a whole file. The first reason to stop is the one that is kept.
pub fn halt(r: *Record) void {
    _ = r.fault.cmpxchgStrong(.none, .halted, .acq_rel, .acquire);
}

pub fn finish(r: *Record) !void {
    const result = r.drain();
    try r.file.sync(r.io);
    return result;
}
pub fn close(r: *Record) void {
    r.file.close(r.io);
    r.alloc.free(r.path);
    r.alloc.free(r.ring);
    r.alloc.destroy(r);
}

/// IEEE float WAV, with WAVEFORMATEXTENSIBLE for more than two channels.
/// Interface channels are numbered inputs with no assigned speaker positions.
fn header(r: *Record, samples: u32) !void {
    var buf: [80]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const multi = r.channels > 2;
    try w.writeAll("RIFF");
    try w.writeInt(u32, r.front() - 8 + samples * 4, .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, if (multi) 40 else 18, .little);
    try w.writeInt(u16, if (multi) 0xfffe else 3, .little);
    try w.writeInt(u16, @intCast(r.channels), .little);
    try w.writeInt(u32, r.rate, .little);
    try w.writeInt(u32, r.rate * r.channels * 4, .little);
    try w.writeInt(u16, @intCast(r.channels * 4), .little);
    try w.writeInt(u16, 32, .little);
    try w.writeInt(u16, if (multi) 22 else 0, .little);
    if (multi) {
        try w.writeInt(u16, 32, .little);
        try w.writeInt(u32, 0, .little);
        try w.writeAll(&.{ 3, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 });
    }
    try w.writeAll("fact");
    try w.writeInt(u32, 4, .little);
    try w.writeInt(u32, samples / r.channels, .little);
    try w.writeAll("data");
    try w.writeInt(u32, samples * 4, .little);
    std.debug.assert(w.buffered().len == r.front());
    try r.file.writePositionalAll(r.io, w.buffered(), 0);
}

fn checkWav(dir: std.Io.Dir, channels: u32, samples: []const f32) !void {
    const bytes = try dir.readFileAlloc(testing.io, "input.wav", testing.allocator, .limited(1 << 20));
    defer testing.allocator.free(bytes);
    const size: usize = if (channels > 2) 80 else 58;
    try testing.expectEqual(size + 4 * samples.len, bytes.len);
    try testing.expectEqualStrings("RIFF", bytes[0..4]);
    try testing.expectEqual(bytes.len - 8, std.mem.readInt(u32, bytes[4..8], .little));
    try testing.expectEqualStrings("WAVEfmt ", bytes[8..16]);
    try testing.expectEqual(channels, std.mem.readInt(u16, bytes[22..24], .little));
    try testing.expectEqual(8000, std.mem.readInt(u32, bytes[24..28], .little));
    try testing.expectEqual(channels * 32000, std.mem.readInt(u32, bytes[28..32], .little));
    try testing.expectEqual(channels * 4, std.mem.readInt(u16, bytes[32..34], .little));
    try testing.expectEqual(32, std.mem.readInt(u16, bytes[34..36], .little));
    if (channels > 2) try testing.expectEqual(0xfffe, std.mem.readInt(u16, bytes[20..22], .little));
    const tag: usize = if (channels > 2) 44 else 20;
    try testing.expectEqual(3, std.mem.readInt(u16, bytes[tag..][0..2], .little));
    try testing.expectEqualStrings("fact", bytes[size - 20 ..][0..4]);
    try testing.expectEqual(samples.len / channels, std.mem.readInt(u32, bytes[size - 12 ..][0..4], .little));
    try testing.expectEqualStrings("data", bytes[size - 8 ..][0..4]);
    try testing.expectEqual(4 * samples.len, std.mem.readInt(u32, bytes[size - 4 ..][0..4], .little));
    for (samples, 0..) |v, i| try testing.expectEqual(@as(u32, @bitCast(v)), std.mem.readInt(u32, bytes[size + 4 * i ..][0..4], .little));
}
test "capture WAV commits complete frames, including the last short callback, without overwriting" {
    for ([_]u32{ 1, 2, 4 }) |channels| {
        var tmp = testing.tmpDir(.{});
        defer tmp.cleanup();
        const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/input.wav", .{tmp.sub_path});
        defer testing.allocator.free(path);
        const r = try open(testing.io, testing.allocator, path, 8000, channels);
        const data = [_]f32{ 0, 0.5, -0.75, 1.3, -0.25, 0.5, 0.3, 1, 0, 0.2, -1, -0.01 };
        {
            defer r.close();
            try checkWav(tmp.dir, channels, &.{});
            r.submit(data[0..8]);
            try r.drain();
            try checkWav(tmp.dir, channels, data[0..8]);
            r.submit(data[8..]);
            try r.finish();
        }
        // The take that is there stays as it is. The next one gets a name of its own.
        for ([_][]const u8{ "input-2.wav", "input-3.wav" }) |next| {
            const again = try open(testing.io, testing.allocator, path, 8000, channels);
            defer again.close();
            try testing.expectEqualStrings(next, std.fs.path.basename(again.path));
            try testing.expect(again.path.len == path.len + 2);
        }
        try checkWav(tmp.dir, channels, &data);
        try testing.expectEqual(58 + @as(u64, if (channels > 2) 22 else 0), (try tmp.dir.statFile(testing.io, "input-3.wav", .{})).size);
    }
}

test "wide capture writes channel 256 on each complete interleaved frame" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/input.wav", .{tmp.sub_path});
    defer testing.allocator.free(path);
    try testing.expectError(error.FormatNotSupported, open(testing.io, testing.allocator, path, 8000, 257));
    const r = try open(testing.io, testing.allocator, path, 8000, 256);
    defer r.close();
    var data: [512]f32 = @splat(0);
    data[255] = 0.75;
    data[511] = -0.25;
    r.submit(&data);
    try r.finish();
    try checkWav(tmp.dir, 256, &data);
}

test "a capture that is halted takes nothing more and stays a whole file" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/input.wav", .{tmp.sub_path});
    defer testing.allocator.free(path);
    const r = try open(testing.io, testing.allocator, path, 8000, 1);
    defer r.close();
    r.submit(&.{ 0.25, -0.5 });
    try r.drain();
    r.submit(&.{0.75});
    r.halt();
    r.submit(&.{1});
    try testing.expectError(error.InputRecordingHalted, r.drain());
    try testing.expectError(error.InputRecordingHalted, r.finish());
    try checkWav(tmp.dir, 1, &.{ 0.25, -0.5, 0.75 });
    // A reason that was there first is not replaced.
    const other = try open(testing.io, testing.allocator, path, 8000, 2);
    defer other.close();
    other.submit(&.{1});
    other.halt();
    try testing.expectError(error.IncompleteInputFrame, other.finish());
}

test "capture WAV wraps the queue and reports overflow with a valid committed prefix" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/input.wav", .{tmp.sub_path});
    defer testing.allocator.free(path);
    const r = try open(testing.io, testing.allocator, path, 8000, 1);
    defer r.close();
    const data = try testing.allocator.alloc(f32, r.ring.len + 5);
    defer testing.allocator.free(data);
    for (data, 0..) |*v, i| v.* = @floatFromInt(i);
    r.submit(data[0..5]);
    try r.drain();
    r.submit(data[5..]);
    r.submit(&.{1});
    try testing.expectError(error.InputRecordingOverflow, r.drain());
    r.submit(&.{2});
    try testing.expectError(error.InputRecordingOverflow, r.finish());
    try checkWav(tmp.dir, 1, data);
}

test "capture WAV rejects incomplete frames and RIFF size overflow before copying" {
    for ([_]bool{ false, true }) |limit_hit| {
        var tmp = testing.tmpDir(.{});
        defer tmp.cleanup();
        const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/input.wav", .{tmp.sub_path});
        defer testing.allocator.free(path);
        const r = try open(testing.io, testing.allocator, path, 8000, 2);
        defer r.close();
        if (limit_hit) {
            // Simulate the last complete stereo frame of a four-gigabyte file.
            const count = r.limit() & ~@as(u32, 1);
            r.written.store(count, .monotonic);
            r.submitted.store(count, .monotonic);
            r.submit(&.{ 0, 0 });
            try testing.expectError(error.InputRecordingTooLarge, r.finish());
            try testing.expectEqual(count, r.submitted.load(.monotonic));
        } else {
            r.submit(&.{ 0.3, -0.4 });
            r.submit(&.{1});
            try testing.expectError(error.IncompleteInputFrame, r.finish());
            try checkWav(tmp.dir, 2, &.{ 0.3, -0.4 });
        }
    }
}

test "capture WAV producer and consumer preserve order across multiple wraps" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/input.wav", .{tmp.sub_path});
    defer testing.allocator.free(path);
    try testing.expectError(error.FormatNotSupported, open(testing.io, testing.allocator, path, 8000, 0));
    const r = try open(testing.io, testing.allocator, path, 8000, 2);
    defer r.close();
    const data = try testing.allocator.alloc(f32, 5 * r.ring.len + 2);
    defer testing.allocator.free(data);
    for (data, 0..) |*v, i| v.* = @as(f32, @floatFromInt(i)) / 65536;
    const Feeder = struct {
        done: std.atomic.Value(bool) = .init(false),
        fn play(f: *@This(), rec: *Record, samples: []const f32) void {
            defer f.done.store(true, .release);
            var start: usize = 0;
            while (start < samples.len) {
                const end = @min(start + 126, samples.len);
                // Simulate the hardware clock without timing assumptions about disk I/O.
                while (end - rec.written.load(.acquire) > rec.ring.len) {
                    if (f.done.load(.acquire)) return;
                    std.atomic.spinLoopHint();
                }
                rec.submit(samples[start..end]);
                start = end;
            }
        }
    };
    var feeder = Feeder{};
    const thread = try std.Thread.spawn(.{}, Feeder.play, .{ &feeder, r, data });
    {
        defer {
            feeder.done.store(true, .release);
            thread.join();
        }
        while (!feeder.done.load(.acquire)) try r.drain();
    }
    try r.finish();
    try checkWav(tmp.dir, 2, data);
}
