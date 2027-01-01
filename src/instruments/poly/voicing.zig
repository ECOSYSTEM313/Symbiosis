//! Per-key coloring for struck instruments. The output of the physical
//! model is available directly, or through one of two filter topologies.
const std = @import("std");
const c = @import("circuits.zig");
const Voice = @This();

band: f32 = 0,
low: f32 = 0,
pole: c.Filter = .{},
style: i32 = -1,
last: f32 = 0,
residual: f32 = 0,

pub fn tick(f: *Voice, mode: i32, sr: f32, input: f32, fc: f32, resonance: f32, drive: f32) f32 {
    const changed = mode != f.style;
    if (changed) {
        f.band = 0;
        f.low = 0;
        f.pole = .{};
    }
    const gain = 0.86 + 0.022 * drive;
    const res = resonance * 0.01;
    var y = input;
    if (mode >= 5) {
        y = f.pole.tick(switch (mode) {
            5 => .ladder,
            6 => .ota,
            else => .diode,
        }, sr, input, fc, res, gain);
    } else if (mode > 0) {
        // Trapezoidal state variable. Damping-normalized band output keeps
        // the notch null at cutoff even as the resonance changes.
        const g = @tan(std.math.pi * std.math.clamp(fc, 12, sr * 0.43) / sr);
        const k = 1.7 - 1.55 * res;
        const x = c.sat(input * gain);
        const b = (f.band + g * (x - f.low)) / (1 + g * (g + k));
        const low = f.low + g * b;
        f.low = 2 * low - f.low;
        f.band = 2 * b - f.band;
        y = switch (mode) {
            1 => low,
            2 => k * b,
            3 => x - low - k * b,
            else => x - k * b,
        };
    }
    // Cancel the discontinuity when the selector moves under a held note.
    if (changed and f.style >= 0) f.residual = f.last - y;
    f.style = mode;
    f.last = y + f.residual;
    if (@abs(f.residual) > 0.000001) f.residual *= @exp(-1400 / sr) else f.residual = 0;
    return f.last;
}

test "struck instrument voicing bypass, notch and switches at audio rates" {
    for ([_]f32{ 32000, 44100, 48000, 96000 }) |sr| {
        var v = Voice{};
        try std.testing.expectEqual(@as(f32, 0.4), v.tick(0, sr, 0.4, 2200, 90, 100));
        for (1..9) |j| {
            const last = v.last;
            const mode: i32 = @intCast(j % 8);
            var energy: f64 = 0;
            for (0..4000) |i| {
                const input = 0.1 * @sin(std.math.tau * 1000 * @as(f32, @floatFromInt(i)) / sr);
                const y = v.tick(mode, sr, input, 1000, 51, 15);
                if (i == 0) try std.testing.expectApproxEqAbs(last, y, 0.000001);
                if (i > 3000) energy += y * y;
                try std.testing.expect(@abs(y) < 2);
            }
            if (mode == 4) try std.testing.expect(energy < 0.003) else try std.testing.expect(energy > 0.01);
        }
    }
}
