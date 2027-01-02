const std = @import("std");
const fx = @import("ecofx.zig");
const read = std.mem.readInt;
const write = std.mem.writeInt;
fn tag(x: []const u8, s: []const u8) bool {
    return std.mem.eql(u8, x, s);
}

const Wave = struct {
    format: u16,
    channels: u16,
    fs: u32,
    bits: u16,
    frames: usize,

    fn parse(reader: *std.Io.Reader, file_size: u64) !Wave {
        var head: [16]u8 = undefined;
        try reader.readSliceAll(head[0..12]);
        if (!tag(head[0..4], "RIFF") or !tag(head[8..12], "WAVE")) return error.ExpectedWave;
        const riff: u64 = read(u32, head[4..8], .little);
        if (riff < 4 or riff + 8 > file_size) return error.InvalidRiffSize;
        var remaining = riff - 4;
        var fmt: ?Wave = null;
        while (remaining >= 8) {
            try reader.readSliceAll(head[0..8]);
            const len: u64 = read(u32, head[4..8], .little);
            const padded = len + (len & 1);
            if (padded + 8 > remaining) return error.TruncatedChunk;
            remaining -= padded + 8;
            if (tag(head[0..4], "data")) {
                var result = fmt orelse return error.MissingFormat;
                const stride = result.channels * (result.bits / 8);
                if (len == 0 or len % stride != 0) return error.InvalidFrames;
                result.frames = @intCast(len / stride);
                return result;
            }
            if (!tag(head[0..4], "fmt ")) {
                try reader.discardAll(@intCast(padded));
                continue;
            }
            if (len < 16 or fmt != null) return error.InvalidFormat;
            try reader.readSliceAll(&head);
            const format = read(u16, head[0..2], .little);
            const ch = read(u16, head[2..4], .little);
            const fs = read(u32, head[4..8], .little);
            const bits = read(u16, head[14..16], .little);
            if ((ch != 1 and ch != 2 and ch != 4) or
                !(format == 1 and (bits == 16 or bits == 24 or bits == 32) or format == 3 and bits == 32))
                return error.UseMonoStereoOrQuadPCM;
            const stride = ch * (bits / 8);
            if (read(u16, head[12..14], .little) != stride or
                read(u32, head[8..12], .little) != @as(u64, fs) * stride) return error.InvalidStride;
            fmt = .{ .channels = ch, .format = format, .bits = bits, .fs = fs, .frames = 0 };
            try reader.discardAll(@intCast(padded - 16));
        }
        return error.MissingData;
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len < 4 or args.len > 7) {
        std.debug.print("ECOFX 4  |  use: ecofx preset.json input.wav output.wav [tail_seconds=4] [timeCV=0] [wetCV=0]\nKinds:\n", .{});
        for (std.enums.values(fx.Kind)) |k| std.debug.print("{s} ", .{@tagName(k)});
        std.debug.print("\n", .{});

        if (args.len == 1 or (args.len == 2 and tag(args[1], "--help"))) return;
        return error.BadArguments;
    }
    const cwd = std.Io.Dir.cwd();
    const config = try std.json.parseFromSliceLeaky(fx.Config, a, try cwd.readFileAlloc(io, args[1], a, .limited(1048576)), .{});
    const ins = try cwd.openFile(io, args[2], .{});
    defer ins.close(io);
    var read_buffer: [16384]u8 = undefined;
    var file_reader = ins.reader(io, &read_buffer);
    const reader = &file_reader.interface;
    const wave = try Wave.parse(reader, try ins.length(io));
    const ch = wave.channels;
    const fs = wave.fs;
    const bits = wave.bits;
    const format = wave.format;
    if (config.sources >= 2 and config.sources <= 4 and ch != 4) return error.ExpectedFourChannels;
    if (config.sources == 5 and ch < 2) return error.ExpectedModulatorAndCarrier;
    const rate: f64 = @floatFromInt(fs);
    try fx.validate(rate, config);
    const tail = if (args.len >= 5) try std.fmt.parseFloat(f64, args[4]) else 4;
    if (!(tail >= 0 and tail <= 300)) return error.BadTail;
    const rack = try a.create(fx.Rack);
    rack.init(rate, config);
    for (0..2) |j| if (args.len >= 6 + j) {
        const m = try std.fmt.parseFloat(f64, args[5 + j]);
        if (!(@abs(m) <= 1)) return error.BadModulation;
        rack.mods[j] = m;
    };
    const inch: usize = ch;
    const step: usize = bits / 8;
    const frames = wave.frames;
    const total = frames + @as(usize, @intFromFloat(rate * tail));
    const outch: u16 = if (config.sources >= 2 and config.sources <= 4) 4 else 2;
    const size = total * outch * 3;
    if (size > 0xffffffff - 36) return error.OutputTooLarge;
    const out = try cwd.createFile(io, args[3], .{ .exclusive = true });
    errdefer cwd.deleteFile(io, args[3]) catch {};
    defer out.close(io);
    var write_buffer: [16384]u8 = undefined;
    var file_writer = out.writer(io, &write_buffer);
    const writer = &file_writer.interface;
    var head: [44]u8 = undefined;
    @memcpy(head[0..4], "RIFF");
    write(u32, head[4..8], @intCast(size + 36), .little);
    @memcpy(head[8..16], "WAVEfmt ");
    write(u32, head[16..20], 16, .little);
    write(u16, head[20..22], 1, .little);
    write(u16, head[22..24], outch, .little);
    write(u32, head[24..28], fs, .little);
    write(u32, head[28..32], fs * outch * 3, .little);
    write(u16, head[32..34], outch * 3, .little);
    write(u16, head[34..36], 24, .little);
    @memcpy(head[36..40], "data");
    write(u32, head[40..44], @intCast(size), .little);
    try writer.writeAll(&head);
    var peak: f64 = 0;
    var clips: usize = 0;
    for (0..total) |i| {
        var x: [4]f64 = @splat(0);
        if (i < frames) {
            for (0..inch) |j| {
                try reader.readSliceAll(head[0..step]);
                x[j] = switch (bits) {
                    16 => @as(f64, @floatFromInt(read(i16, head[0..2], .little))) / 32768,
                    24 => @as(f64, @floatFromInt(read(i24, head[0..3], .little))) / 8388608,
                    else => if (format == 3) @as(f32, @bitCast(read(u32, head[0..4], .little))) else @as(f64, @floatFromInt(read(i32, head[0..4], .little))) / 2147483648,
                };
                if (!std.math.isFinite(x[j])) return error.NonFiniteInput;
            }
            if (ch == 1) x[1] = x[0];
        }
        const y = rack.tick(x);
        for (0..outch) |j| {
            if (!std.math.isFinite(y[j])) return error.NonFiniteOutput;
            peak = @max(peak, @abs(y[j]));
            if (@abs(y[j]) >= 1) clips += 1;
            write(i24, head[0..3], @intFromFloat(@round(std.math.clamp(y[j] * 8388608, -8388608, 8388607))), .little);
            try writer.writeAll(head[0..3]);
        }
    }
    try writer.flush();
    std.debug.print("{s} • {d} Hz • {d} frames • peak {d:.5} • {d} samples at/over FS\n", .{ @tagName(config.profile), fs, total, peak, clips });
    for (config.patches, 0..) |p, i| if (p.kind == .tuner and rack.blocks[i].period > 0) {
        std.debug.print("slot {d} final estimate {d:.2} Hz\n", .{ i, rate / rack.blocks[i].period });
    };
}
