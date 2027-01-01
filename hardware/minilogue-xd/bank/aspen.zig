//! Aspen Grove's additive drawbars, reduced to nine partials for the xd.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Aspen Grove",
    .params = .{ "Brightness", "Even", "Stretch", "Comb", "Bloom", "Shimmer" },
    .defaults = .{ 40, 75, 10, 15, 14, 12 },
    .shape = "Spectrum",
    .shift = "Glass",
    .what = "Morph a harmonic series into organ drawbars and stretched glass tones.",
    .source = "src/synth/additive.zig",
};

const organ = [9]f32{ 1, 0.75, 0.55, 0.45, 0, 0.32, 0, 0.28, 0 };
const glass = [9]f32{ 1, 0, 0, 0.8, 0, 0, 0, 0, 0.53 };
const teeth = [4]f32{ 0, 0.5, 1, 0.5 };

pub const Voice = struct {
    phases: [9]f32 = @splat(0),
    wobble: f32 = 0,
    age: f32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const Partial = struct { jump: f32, level: f32, rise: f32 };
        var partials: [9]Partial = undefined;
        var mass: f32 = 0;
        for (&partials, 0..) |*part, i| {
            const h: f32 = @floatFromInt(i + 1);
            const jump = step * h * (1 + 0.002 * p[2] * p[2] * (h * h - 1));
            const spectrum = d.mix(d.mix(1 / h, organ[i], p[6]), glass[i], p[7]);
            const tilt = 1 + (p[0] - 0.5) * 0.2 * (h - 1);
            const comb = 1 - p[3] * teeth[i % 4];
            const even: f32 = if (i % 2 == 1) p[1] else 1;
            const room: f32 = if (i == 0) 1 else @max(0, @min(1, (0.47 - jump) * 12.5));
            const level = spectrum * tilt * comb * even * room;
            mass += level;
            part.* = .{
                .jump = @min(0.49, jump),
                .level = level,
                .rise = 1 / @max(1 / d.rate, 0.065 * p[4] * p[4] * (h - 1)),
            };
        }
        const gain = 0.88 / mass;
        for (out) |*s| {
            v.age = @min(1, v.age + 1 / d.rate);
            const sway = 0.25 * p[5] * d.sine(v.wobble);
            v.wobble = d.wrap(v.wobble + 0.71 / d.rate);
            var sum: f32 = 0;
            for (&v.phases, &partials, 0..) |*phase, part, i| {
                const movement: f32 = if (i == 0) 1 else if (i % 2 == 0) 1 + sway else 1 - sway;
                sum += part.level * movement * @min(1, v.age * part.rise) * d.sine(phase.*);
                phase.* += part.jump;
                if (phase.* >= 1) phase.* -= 1;
            }
            s.* = d.q31(sum * gain);
        }
    }
};
