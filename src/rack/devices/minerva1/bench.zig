const std = @import("std");
const eml = @import("eml.zig");
pub fn main(init: std.process.Init) !void {
    var buffer: [4096]u8 = undefined;
    var file = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &file.interface;
    try out.writeAll("drive,hz,lp_dB,bp_dB,hp_dB\n");
    for ([_]f64{ 0.00001, 2 }) |drive| {
        for ([_]f64{ 100, 250, 500, 1000, 2000, 4000, 8000, 12000 }) |hz| {
            var filter: eml.Filter = .{};
            var re: [3]f64 = @splat(0);
            var im: [3]f64 = @splat(0);
            for (0..9600) |i| {
                const t = 2 * std.math.pi * hz * @as(f64, @floatFromInt(i)) / 48000;
                const r = filter.tick(48000, @sin(t), 1000, 2, drive);
                if (i < 4800) continue;
                for ([_]f64{ r.lp, r.bp, r.hp }, 0..) |v, j| {
                    re[j] += v * @cos(t);
                    im[j] += v * @sin(t);
                }
            }
            try out.print("{d:.5},{d:.0}", .{ drive, hz });
            for (re, im) |x, y| try out.print(",{d:.4}", .{20 * @log10(@sqrt(x * x + y * y) / (2400 * drive))});
            try out.writeByte('\n');
        }
    }
    try out.flush();
}
