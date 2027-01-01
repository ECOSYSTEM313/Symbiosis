//! The Boulder Protein's pitch sweep, quarter keyboard tracking and noise click.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Boulder",
    .params = .{ "Deep", "Bend", "Snap", "Length", "Click", "Drive" },
    .defaults = .{ 43, 52, 60, 52, 25, 21 },
    .shape = "Knock",
    .shift = "Sub",
    .what = "A deep kick with a quick pitch drop, a noise click and a soft drive stage.",
    .source = "src/protein/library.zig",
};

// Scalar form of the Protein VM's exp2 for nonnegative sweeps up to 8 octaves.
pub fn octaveRatio(x: f32) f32 {
    const n: u32 = @intFromFloat(x);
    const f = x - @as(f32, @floatFromInt(n));
    const scale: f32 = @bitCast((127 + n) << 23);
    const high = 0.05550411 + f * (0.00961813 + f * (0.00133336 + f * 0.00016907));
    return scale * (1 + f * (0.69314718 + f * (0.24022651 + f * high)));
}

pub const Voice = struct {
    phase: f32 = 0,
    bass: f32 = 0,
    bend: f32 = 1,
    amp: f32 = 1,
    impact: f32 = 1,
    last: f32 = 0,
    rng: u32 = 0xe62a42e1,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const key = @sqrt(@sqrt(step * (d.rate / 261.6256)));
        const root = 30 * octaveRatio(1.584963 * p[0]) * key / d.rate;
        const snap = d.decay(5 * octaveRatio(4.584963 * p[2]));
        const tail = d.decay(60 * octaveRatio(5.380822 * p[3]));
        const click = d.decay(8);
        const drive = octaveRatio(3.986314 * p[5]);
        for (out) |*q| {
            const distance = root * octaveRatio(v.bend * (5 * p[1]));
            const body = d.mix(d.sine(v.phase), d.sine(2 * v.phase), 0.44 * p[6]);
            const drum = d.mix(body, d.sine(v.bass), 0.58 * p[7]) * v.amp;
            const hit = d.noise(&v.rng);
            v.last += (hit - v.last) * 0.28;
            const tick = (hit - v.last) * v.impact * p[4];
            // Rational tanh approximation. The slope reaches zero at +/-3.
            const x = @max(-3, @min(3, drive * (drum + tick)));
            q.* = d.q31(0.8 * x * (27 + x * x) / (27 + 9 * x * x));
            v.phase = d.wrap(v.phase + distance);
            v.bass = d.wrap(v.bass + distance * 0.5);
            v.amp *= tail;
            v.impact *= click;
            v.bend *= snap;
        }
    }
};
