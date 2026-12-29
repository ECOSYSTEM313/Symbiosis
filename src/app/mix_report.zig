//! An explicit, measurement-only export for an offline mix review.
//! No project serializer, file names or audio buffers enter this format.
const std = @import("std");
const Session = @import("session.zig");
const Strip = @import("../rack/strip.zig");
const Reading = @import("../rack/analysis.zig").Reading;

const Master = struct {
    integrated_lufs: f32,
    short_lufs: f32,
    momentary_lufs: f32,
    true_peak_dbtp: f32,
    range_lu: f32,
    recent_correlation: f32,
    recent_crest_db: f32,
    bands_dbfs: [3]f32,
};
const Channel = struct {
    index: usize,
    fader_pct: i32,
    pan_pct: i32,
    width_pct: i32,
    trim_db: f32,
    offset_db: f32,
    mute: bool,
    solo: bool,
};
const Report = struct { symbiosis_mix: u8 = 1, master: Master, channels: []const Channel };

/// Called by the editor, using the last complete reading it already holds.
pub fn write(io: std.Io, alloc: std.mem.Allocator, path: []const u8, s: *const Session, reading: Reading) !void {
    if (reading.integrated <= -70) return error.NoMeasurement;
    for ([_]f32{ reading.integrated, reading.short, reading.momentary, reading.peak, reading.range, reading.correlation, reading.crest } ++ reading.bands) |v| {
        if (!std.math.isFinite(v)) return error.NoMeasurement;
    }
    var channels: [Session.max_strips]Channel = undefined;
    var count: usize = 0;
    for (s.strips.items) |*track| {
        // Follow the order of the mixer, including groups and returns. A
        // frozen track is already represented by its replacement strip.
        if (track.under != 0) continue;
        const m = track.channel;
        channels[count] = .{
            .index = count + 1,
            .fader_pct = m.nearest(0),
            .pan_pct = m.nearest(1),
            .width_pct = m.nearest(Strip.width),
            .trim_db = @as(f32, @floatFromInt(m.nearest(Strip.trim))) / 10,
            .offset_db = @as(f32, @floatFromInt(m.nearest(Strip.offset))) / 10,
            .mute = m.nearest(2) != 0,
            .solo = m.nearest(3) != 0,
        };
        count += 1;
    }
    const report = Report{
        .master = .{
            .integrated_lufs = reading.integrated,
            .short_lufs = reading.short,
            .momentary_lufs = reading.momentary,
            .true_peak_dbtp = reading.peak,
            .range_lu = reading.range,
            .recent_correlation = reading.correlation,
            .recent_crest_db = reading.crest,
            .bands_dbfs = reading.bands,
        },
        .channels = channels[0..count],
    };
    const data = try std.json.Stringify.valueAlloc(alloc, report, .{});
    defer alloc.free(data);
    var tmp = try std.Io.Dir.cwd().createFileAtomic(io, path, .{ .replace = true });
    defer tmp.deinit(io);
    try tmp.file.writeStreamingAll(io, data);
    try tmp.file.sync(io);
    try tmp.replace(io);
}

const testing = std.testing;
test "mix report writes only measurements and anonymous mixer controls in display order" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const alloc = testing.allocator;
    const io = testing.io;
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/private-title.json", .{tmp.sub_path});
    defer alloc.free(path);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    _ = try s.addTrack(.audio);
    _ = try s.addTrack(.back);
    s.strips.items[0].name = .from("private-title");
    const m = s.strips.items[0].channel;
    m.set(1, -53);
    m.set(Strip.trim, -35);
    m.set(Strip.offset, 21);
    s.strips.items[1].under = s.strips.items[0].module.id;
    s.strips.items[2].channel.set(2, 1);
    try tmp.dir.writeFile(io, .{ .sub_path = "private-title.json", .data = "old" });
    try write(io, alloc, path, s, .{ .integrated = -17.3, .peak = -1.5, .bands = .{ -22, -30, -39 } });
    const bytes = try tmp.dir.readFileAlloc(io, "private-title.json", alloc, .limited(65536));
    defer alloc.free(bytes);
    try testing.expect(std.mem.find(u8, bytes, "private-title") == null);
    const parsed = try std.json.parseFromSlice(Report, alloc, bytes, .{});
    defer parsed.deinit();
    try testing.expectEqual(1, parsed.value.symbiosis_mix);
    try testing.expectEqual(-1.5, parsed.value.master.true_peak_dbtp);
    try testing.expectEqual(-30, parsed.value.master.bands_dbfs[1]);
    const controls = parsed.value.channels;
    try testing.expectEqual(2, controls.len);
    try testing.expectEqual(1, controls[0].index);
    try testing.expectEqual(-53, controls[0].pan_pct);
    try testing.expectEqual(-3.5, controls[0].trim_db);
    try testing.expectEqual(2, controls[1].index);
    try testing.expect(controls[1].mute);
    try testing.expectEqual(21, m.get(Strip.offset));
}

test "mix report refuses empty and invalid readings before replacing an earlier file" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const alloc = testing.allocator;
    const io = testing.io;
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/mix.json", .{tmp.sub_path});
    defer alloc.free(path);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try tmp.dir.writeFile(io, .{ .sub_path = "mix.json", .data = "keep" });
    for ([_]Reading{ .{}, .{ .integrated = -70 }, .{ .integrated = std.math.nan(f32) }, .{ .integrated = -18, .peak = std.math.inf(f32) } }) |bad| {
        try testing.expectError(error.NoMeasurement, write(io, alloc, path, s, bad));
    }
    const bytes = try tmp.dir.readFileAlloc(io, "mix.json", alloc, .limited(32));
    defer alloc.free(bytes);
    try testing.expectEqualStrings("keep", bytes);
}
