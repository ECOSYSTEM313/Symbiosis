//! Katydid's pulsar synthesis. The key clocks a train of short, pitched chirps.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Katydid",
    .params = .{ "Key Track", "Cycles", "Scatter", "Second", "Rich", "Strike" },
    .defaults = .{ 25, 38, 4, 23, 15, 15 },
    .shape = "Formant",
    .shift = "Glide",
    .what = "Slide a windowed burst through two formants once per note cycle.",
    .source = "src/synth/pulsar.zig",
};

pub const Voice = struct {
    phase: f32 = 1,
    seed: u32 = 0x6d2b79f5,
    ratio: f32 = 0,
    width_inv: f32 = 0,
    second: f32 = 0,
    rich: f32 = 0,
    glide: f32 = 0,
    dc: f32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const hz = 360 + 3700 * p[6] * p[6];
        const formant = d.mix(hz / d.rate, step * (hz / 261.625565), p[0]);
        const cycles = 0.88 + 3.5 * p[1];
        const room = @max(0, @min(1, (0.32 - step) * 6));
        for (out) |*s| {
            if (v.phase >= 1) {
                // Latch each burst at its silent boundary. Keep the fractional
                // overrun so that the repetition rate follows the key exactly.
                v.phase -= 1;
                const scattered = formant * (1 + 0.17 * p[2] * d.noise(&v.seed));
                const carrier = @min(0.31 / (1 + p[7]), @max(step * 1.35, scattered));
                v.ratio = carrier / @max(step, 1e-7);
                v.width_inv = @max(1, v.ratio / cycles);
                v.glide = 0.5 * p[7];
                const top = carrier * (1 + p[7]);
                v.second = 0.42 * p[3] * @max(0, @min(1, (0.45 - 1.63 * top) * 10));
                v.rich = 0.32 * p[4] * @max(0, @min(1, (0.45 - 3 * top) * 10));
            }
            const u = v.phase * v.width_inv;
            var burst: f32 = 0;
            if (u < 1) {
                const phase = v.phase * v.ratio * (1 + v.glide * u);
                const tone = d.sine(phase) + v.second * d.sine(1.63 * phase) + v.rich * d.sine(3 * phase);
                const hann = 0.5 - 0.5 * d.sine(0.25 + u);
                const window = hann * d.mix(1, 2.5 * (1 - u) * (1 - u), p[5]);
                burst = room * window * tone / (1 + v.second + v.rich);
            }
            v.dc += 0.0015 * (burst - v.dc);
            s.* = d.q31(0.24 * d.sine(v.phase) + 0.62 * (burst - v.dc));
            v.phase += step;
        }
    }
};
