//! Firefly Protein. A triangular strike drives an asymmetrical low-pass gate.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Firefly",
    .params = .{ "Ratio", "Glow", "Strike", "Hold", "Pure", "Shade" },
    .defaults = .{ 33, 34, 33, 8, 5, 12 },
    .shape = "Folds",
    .shift = "Bend",
    .what = "A folded sine strikes a low-pass gate that darkens as the note rings out.",
    .source = "src/protein/library.zig",
};

pub const Voice = struct {
    phase: f32 = 0,
    mod: f32 = 0,
    rising: bool = true,
    hit: f32 = 0,
    light: f32 = 0,
    lp1: f32 = 0,
    lp2: f32 = 0,
    prev: f32 = 0,
    dc: f32 = 0,

    fn folded(phase: f32, mod: f32, bend: f32, drive: f32) f32 {
        const signal = d.sine(phase + d.sine(mod) * bend) * drive;
        return 1 - @abs(4 * d.wrap((signal + 1) * 0.25) - 2);
    }

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const ratio: f32 = @floatFromInt(@as(u32, @intFromFloat(1.5 + 6 * p[0])));
        const speed = step * ratio;
        const down = 1 - d.decay(2 * (30 + 1970 * p[1] * p[1]));
        const up = 1 - d.decay(12);
        const release = 1 / (48 * (4 + 190 * p[2] * p[2]));
        const room = @max(0, @min(1, (0.45 - speed) * 3));
        const bend = 0.3 * p[7] * room;
        const drive = 1 + 5 * p[6] * @max(0, @min(1, (0.4 - step) * 4));
        for (out) |*s| {
            if (v.rising) {
                v.hit = @min(1, v.hit + 1.0 / 48.0);
                v.rising = v.hit < 1;
            } else v.hit = @max(0, v.hit - release);

            // Fold twice per sample, then average through a three-tap filter.
            const amount = bend * (v.hit + 0.2);
            const now = folded(v.phase, v.mod, amount, drive);
            const half = folded(v.phase + 0.5 * step, v.mod + 0.5 * speed, amount, drive);
            const wave = (v.prev + 2 * now + half) * 0.25;
            v.prev = half;

            const target = @min(1, 1.5 * v.hit + 0.72 * p[3]);
            const follow = if (target > v.light) up else down * (0.3 + 2 * v.light);
            v.light += (target - v.light) * follow;
            const bright = v.light * (1 - 0.65 * p[5]);
            const square = bright * bright;
            const rate = 0.004 + square * (0.14 + 0.84 * square);
            v.lp1 += rate * (wave - v.lp1);
            v.lp2 += rate * (v.lp1 - v.lp2);
            v.dc += 0.0013 * (v.lp2 - v.dc);
            const gate = (v.lp2 - v.dc) * v.light;
            const pure = d.sine(v.phase);
            s.* = d.q31(d.mix(gate, pure, 0.075 + 0.75 * p[4]) * 0.81);
            v.phase = d.wrap(v.phase + step);
            v.mod = d.wrap(v.mod + speed);
        }
    }
};
