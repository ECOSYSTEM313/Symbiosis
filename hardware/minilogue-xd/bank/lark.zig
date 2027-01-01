//! Lark's glottal flow and four parallel vowel formants in one singer.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Lark",
    .params = .{ "Body", "Focus", "Breath", "Halo", "Press", "Vibrato" },
    .defaults = .{ 30, 38, 12, 20, 30, 19 },
    .shape = "Vowel",
    .shift = "Voice",
    .what = "Sweep a breathy singing voice through oo, oh, ah, eh and ee.",
    .source = "src/synth/choir.zig",
};

const vowels = [5][4]f32{
    .{ 310, 740, 2240, 3250 },
    .{ 460, 840, 2360, 3300 },
    .{ 680, 1140, 2450, 3380 },
    .{ 500, 1750, 2500, 3400 },
    .{ 280, 2120, 2780, 3520 },
};
const widths = [4]f32{ 72, 95, 135, 170 };
const levels = [4]f32{ 1, 0.55, 0.22, 0.12 };

pub const Voice = struct {
    phase: f32 = 0,
    states: [4][2]f32 = @splat(@splat(0)),
    seed: u32 = 0x51a7,
    air: f32 = 0,
    wobble: f32 = 0,
    bloom: f32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const Filter = struct { a1: f32, a2: f32, a3: f32, gain: f32 };
        var filters: [4]Filter = undefined;
        const ix: usize = @intFromFloat(@min(3, p[6] * 4));
        const frac = p[6] * 4 - @as(f32, @floatFromInt(ix));
        for (&filters, 0..) |*filter, i| {
            const hz = d.mix(vowels[ix][i], vowels[ix + 1][i], frac) * (1 + 0.24 * p[7]);
            const damping = @max(0.025, widths[i] / (hz * (0.55 + 1.65 * p[1])));
            // Small-angle tangent for the bounded formant range (under 4400 Hz).
            const a = 3.14159265 * hz / d.rate;
            const g = a * (1 + a * a * (0.33333333 + 0.13333333 * a * a));
            const a1 = 1 / (1 + g * (g + damping));
            const a2 = g * a1;
            filter.* = .{ .a1 = a1, .a2 = a2, .a3 = g * a2, .gain = damping * levels[i] };
        }
        const opening = 1 / (0.75 - 0.33 * p[4]);
        const room = @max(0, @min(1, (0.22 - step) * 8));
        for (out) |*s| {
            const u = @min(1, v.phase * opening);
            const bell = u * (1 - u);
            const flow = 5.19615 * bell * (1 - 2 * u);
            v.air += 0.45 * (d.noise(&v.seed) - v.air);
            const breath = 0.3 * p[2] * v.air * (0.2 + 12.8 * bell * bell);
            const x = breath + room * (flow + 0.18 * p[3] * d.sine(2 * v.phase));
            var sum: f32 = 0;
            for (&v.states, &filters) |*z, f| {
                const v3 = x - z[1];
                const band = f.a1 * z[0] + f.a2 * v3;
                const low = z[1] + f.a2 * z[0] + f.a3 * v3;
                z.* = .{ 2 * band - z[0], 2 * low - z[1] };
                sum += band * f.gain;
            }
            const y = 2.4 * sum + (0.22 + 0.22 * p[0]) * d.sine(v.phase);
            s.* = d.q31(y / (1 + 0.6 * @abs(y)));
            v.bloom = @min(1, v.bloom + 1 / (0.45 * d.rate));
            v.phase = d.wrap(v.phase + step * (1 + 0.011 * p[5] * v.bloom * d.sine(v.wobble)));
            v.wobble = d.wrap(v.wobble + 5.3 / d.rate);
        }
    }
};
