//! Barrow Protein. Divide the root frequency by three whole numbers.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Barrow",
    .params = .{ "Second", "Third", "Fourth", "Detune", "Tilt", "Heat" },
    .defaults = .{ 9, 18, 36, 0, 50, 0 },
    .shape = "Below",
    .shift = "Round",
    .what = "Three divided saws below the root, each with an independent divisor from 1 to 12.",
    .source = "src/protein/library.zig",
};

fn divisor(parameter: f32) f32 {
    return @floatFromInt(@as(u32, @intFromFloat(1.5 + 11 * parameter)));
}

pub const Voice = struct {
    phase: [4]f32 = @splat(0),
    dc: f32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const detune = 0.008 * p[3];
        const rates = [4]f32{
            step,
            @min(0.49, step * (1 + detune) / divisor(p[0])),
            step / divisor(p[1]),
            step * (1 - detune) / divisor(p[2]),
        };
        const tilt = (p[4] - 0.5) * 1.8;
        const weight = [4]f32{ 1 - p[6] * 0.7, 0.6 * p[6] * (1 - tilt), 0.6 * p[6], 0.6 * p[6] * (1 + tilt) };
        const drive = 1 + 3 * p[5];
        for (out) |*s| {
            var sum: f32 = 0;
            inline for (0..4) |i| {
                const phase = v.phase[i];
                // Match the sign of the saw's fundamental throughout the morph.
                const wave = d.mix(d.saw(phase, rates[i]), -d.sine(phase), p[7]);
                sum += wave * weight[i];
                v.phase[i] = d.wrap(phase + rates[i]);
            }
            const hot = sum * drive * 0.5;
            const tone = hot / (1 + p[5] * @abs(hot));
            // Keep the long divided waves and remove bias introduced by drive.
            v.dc += 0.00052 * (tone - v.dc);
            s.* = d.q31((tone - v.dc) * 0.86);
        }
    }
};
