//! Glass Reed Protein. The reed feeds back one sample into its own phase.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Glass Reed",
    .params = .{ "Ratio", "Fall", "Detune", "Hold", "Octave", "Pure" },
    .defaults = .{ 14, 41, 0, 7, 0, 0 },
    .shape = "Bite",
    .shift = "Edge",
    .what = "A feedback sine bends a second sine, then fades into a clear sustained tone.",
    .source = "src/protein/library.zig",
};

pub const Voice = struct {
    phase: f32 = 0,
    mod: f32 = 0,
    reed: f32 = 0,
    bright: f32 = 1,
    dc: f32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const ratio: f32 = @floatFromInt(@as(u32, @intFromFloat(1.5 + 7 * p[0])));
        const speed = step * ratio * (1 + 0.013 * p[2]);
        const fall = d.decay(20 + 3980 * p[1] * p[1]);
        // Reduce sidebands as the modulator approaches Nyquist. The carrier
        // keeps the original pitch even when the modulator is out of range.
        const room = @max(0, @min(1, (0.45 - speed) * 3));
        const bite = p[6] * room;
        const edge = 0.3 * p[7] * room;
        const octave = 0.43 * p[4] * @max(0, @min(1, (0.24 - step) * 8));
        for (out) |*s| {
            v.reed = d.sine(v.mod + v.reed * edge);
            const index = bite * d.mix(v.bright, 1, p[3]);
            const phase = v.phase + v.reed * index;
            const tone = d.mix(d.sine(phase), d.sine(phase * 2), octave);
            const sound = d.mix(tone, d.sine(v.phase), p[5] * 0.9);
            v.dc += 0.0013 * (sound - v.dc);
            s.* = d.q31((sound - v.dc) * 0.61);
            v.bright *= fall;
            v.phase = d.wrap(v.phase + step);
            v.mod = d.wrap(v.mod + speed);
        }
    }
};
