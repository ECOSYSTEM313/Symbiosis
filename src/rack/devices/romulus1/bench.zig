//! Synchronous detection on whole cycles. Compare low-pass cores at the same
//! nominal frequency before the rack mixer and amplifier. No audio files or I/O
//! other than the CSV stream. The pole path includes its 2x resampler.
const std = @import("std");
const c = @import("circuits.zig");

const Meter = struct {
    re: f64 = 0,
    im: f64 = 0,
    fn feed(m: *Meter, x: f64, phase: f64) void {
        m.re += x * @sin(phase);
        m.im += x * @cos(phase);
    }
    fn db(m: Meter, scale: f64) f64 {
        return 20 * @log10(@max(1e-15, @sqrt(m.re * m.re + m.im * m.im) / scale));
    }
};

fn measure(rate: u32, hz: u32, amplitude: f32) [2]Meter {
    const sr: f64 = @floatFromInt(rate);
    const f: f64 = @floatFromInt(hz);
    // At zero feedback the four equal poles have -12.04 dB response
    // at their individual cutoff. A Butterworth SVF has -3.01 dB.
    var pole = c.Vcf2100Os2x{};
    pole.core.drive = 1;
    var mode = c.Vcf2140{};
    var result: [2]Meter = @splat(.{});
    const frames = rate / 10;
    for (0..2 * frames) |i| {
        const phase = std.math.tau * f * @as(f64, @floatFromInt(i)) / sr;
        const x: f32 = @floatCast(@sin(phase) * amplitude);
        const a = pole.tick(x, 1000, 0, 1 / sr);
        const b = mode.tick(x, 1000, @sqrt(0.5), .{}, 1 / sr);
        if (i < frames) continue;
        result[0].feed(a, phase);
        result[1].feed(b, phase);
    }
    return result;
}
pub fn main(init: std.process.Init) !void {
    var buf: [4096]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buf);
    const out = &writer.interface;
    try out.writeAll("sample_rate,amplitude,hz,pole_dB,mode_dB\n");
    for ([_]u32{ 44100, 48000, 96000 }) |rate| {
        for ([_]f32{ 0.001, 1 }) |amp| {
            for ([_]u32{ 100, 250, 500, 1000, 2000, 4000, 8000, 12000 }) |hz| {
                const pair = measure(rate, hz, amp);
                const scale = @as(f64, @floatFromInt(rate / 10)) * amp * 0.5;
                try out.print("{d},{d:.3},{d},{d:.4},{d:.4}\n", .{ rate, amp, hz, pair[0].db(scale), pair[1].db(scale) });
            }
        }
    }
    try out.flush();
}

test "Romulus1 individual pole and state-variable low-pass reference responses" {
    for ([_]u32{ 44100, 48000, 96000 }) |rate| {
        const amp: f32 = 0.001;
        const pair = measure(rate, 1000, amp);
        const scale = @as(f64, @floatFromInt(rate / 10)) * amp * 0.5;
        try std.testing.expectApproxEqAbs(@as(f64, -12.0412), pair[0].db(scale), 0.05);
        try std.testing.expectApproxEqAbs(@as(f64, -3.0103), pair[1].db(scale), 0.01);
    }
}
