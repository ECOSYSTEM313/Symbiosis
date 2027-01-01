//! Basalt. Three independently damped modes excited by the same impact.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Basalt",
    .params = .{ "Rings", "Metal", "Hard", "Grain", "Overtones", "Drive" },
    .defaults = .{ 33, 30, 38, 41, 60, 22 },
    .shape = "Mallet",
    .shift = "Damping",
    .what = "Three ringing modes move from wooden bar ratios to bell partials.",
    .source = "src/protein/library.zig",
};

const Coeff = struct {
    c: f32,
    s: f32,
    level: f32,

    // With a long decay, small interpolation errors in the sine table
    // become audible. Normalize the rotation before applying the loss.
    fn init(freq: f32, ms: f32, gain: f32) Coeff {
        const step = @min(0.49, freq);
        const c = d.sine(step + 0.25);
        const s = d.sine(step);
        const mag = d.decay(ms) * (1.5 - 0.5 * (c * c + s * s));
        const band = @max(0, @min(1, (0.49 - freq) * 12.5));
        return .{ .s = s * mag, .c = c * mag, .level = gain * band };
    }
};

const Mode = struct {
    re: f32 = 0,
    im: f32 = 0,

    fn tick(m: *Mode, f: Coeff, force: f32) f32 {
        const a = m.re + force;
        m.re = f.c * a - f.s * m.im;
        m.im = f.s * a + f.c * m.im;
        return f.level * m.im;
    }
};

pub const Voice = struct {
    base: Mode = .{},
    mid: Mode = .{},
    top: Mode = .{},
    strike: f32 = 1,
    pulse: f32 = 1,
    rng: u32 = 0xf67b0057,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const rings = 40 + 5960 * p[0] * p[0];
        const hard = 0.3 + 11.7 * p[2] * p[2];
        const attack = d.decay(hard);
        const texture = 0.42 * p[3] / @sqrt(hard);
        const strength = (0.24 + p[4]) * (1 - 0.93 * p[6]);
        const fade = 1 - 0.84 * p[7];
        const a = Coeff.init(@min(0.41, step), rings, 1);
        const b = Coeff.init(step * d.mix(3.93, 2.41, p[1]), rings * 0.6 * fade, 0.72 * strength);
        const c = Coeff.init(step * d.mix(9.2, 3.89, p[1]), rings * 0.35 * fade, 0.48 * strength);
        for (out) |*q| {
            const strike = v.pulse + d.noise(&v.rng) * v.strike * texture;
            v.pulse = 0;
            v.strike *= attack;
            const x = v.base.tick(a, strike) + v.mid.tick(b, strike) + v.top.tick(c, strike);
            const y = x * (0.50 + 2.8 * p[5]);
            q.* = d.q31(0.84 * y / @sqrt(1 + y * y));
        }
    }
};
