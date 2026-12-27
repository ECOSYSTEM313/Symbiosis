const std = @import("std");
const wav = @import("wav.zig");
const beats = @import("beats.zig");
const key = @import("key.zig");
const stretch = @import("stretch.zig");
comptime {
    if (@import("builtin").target.cpu.arch.endian() != .little) @compileError("Requires little-endian target");
}
pub fn main(init: std.process.Init) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    const eq = std.mem.eql;
    if (args.len < 3) {
        std.debug.print("relay analyze input.wav | grid input.wav bpm anchor_seconds | stretch input.wav output.wav duration_ratio\n", .{});
        return error.Usage;
    }
    const buf = try std.Io.Dir.cwd().readFileAllocOptions(init.io, args[2], a, .limited(1024 * 1024 * 1024), .of(i16), null);
    const s = try wav.parse(buf);
    var output: [4096]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &output);
    const out = &writer.interface;
    if (eq(u8, args[1], "stretch") and args.len == 5) {
        const data = try stretch.render(a, s, try std.fmt.parseFloat(f64, args[4]));
        return wav.write(init.io, args[3], .{ .rate = s.rate, .channels = s.channels, .data = data });
    }
    var g: ?beats.Grid = null;
    if (eq(u8, args[1], "grid") and args.len == 5) {
        const bpm = try std.fmt.parseFloat(f64, args[3]);
        const anchor = try std.fmt.parseFloat(f64, args[4]);
        if (!(bpm >= 20 and bpm <= 400 and anchor >= 0 and anchor < @as(f64, @floatFromInt(s.frames())) / @as(f64, @floatFromInt(s.rate)))) return error.BadGrid;
        g = .{ .bpm = bpm, .anchor = anchor, .score = 0 };
    } else if (eq(u8, args[1], "analyze") and args.len == 3) {
        g = try beats.detect(a, s);
    } else return error.Usage;
    const duration = @as(f64, @floatFromInt(s.frames())) / @as(f64, @floatFromInt(s.rate));
    try out.print("{{\"duration_seconds\":{d:.6},\"key\":", .{duration});
    if (key.detect(s)) |k| try out.print("\"{s} {s}\",\"camelot\":\"{d}{s}\"", .{ k.root, k.mode, k.camelot, k.letter }) else try out.writeAll("null,\"camelot\":null");
    if (g) |grid| {
        try out.print(",\"bpm\":{d:.3},\"beats_seconds\":[", .{grid.bpm});
        var i: usize = 0;
        while (grid.time(i) < duration) : (i += 1) {
            if (i != 0) try out.writeByte(',');
            try out.print("{d:.6}", .{grid.time(i)});
        }
        try out.writeAll("]}\n");
    } else try out.writeAll(",\"bpm\":null,\"beats_seconds\":[]}\n");
    try out.flush();
}
