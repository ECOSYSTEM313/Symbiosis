//! Starlings Protein. Fold the stereo swarm down to seven equal saws.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Starlings",
    .params = .{ "Floor", "Air band", "Center", "Sub", "Motion", "Shade" },
    .defaults = .{ 35, 50, 19, 0, 8, 5 },
    .shape = "Spread",
    .shift = "Air",
    .what = "Seven detuned saws with a wind band that follows the played pitch.",
    .source = "src/protein/library.zig",
};

pub const Voice = struct {
    // Stagger the attacks. Leave a gap in the circle so the fundamental
    // remains audible even if the player turns the spread all the way down.
    phases: [7]f32 = .{ 0.00, 0.37, 0.14, 0.51, 0.28, 0.05, 0.42 },
    seed: u32 = 0x721d1b43,
    band: f32 = 0,
    low: f32 = 0,
    floor: f32 = 0,
    dark: f32 = 0,
    lfo: f32 = 0,
    bass: f32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const hp = (20 + 580 * p[0] * p[0]) * (6.283185 / d.rate);
        const angle = 0.5 * @min(0.42, step * (1 + 6 * p[1]));
        const g = d.sine(angle) / d.sine(angle + 0.25);
        const k = 0.824;
        const norm = 1 / (1 + g * (g + k));
        const spread = 80 * 0.00057762 * p[6];
        for (out) |*s| {
            const motion = p[4] * 0.003 * d.sine(v.lfo);
            var sum: f32 = 0;
            var center: f32 = 0;
            inline for (0..7) |i| {
                const off = (@as(f32, @floatFromInt(i)) - 3) * (1.0 / 3.0);
                const speed = @min(0.49, step * (1 + off * spread + off * off * motion));
                const phase = v.phases[i];
                const y = d.saw(phase, speed);
                if (i == 3) center = y;
                sum += y;
                const next = phase + speed;
                v.phases[i] = if (next >= 1) next - 1 else next;
            }
            const a = (v.band + g * (d.noise(&v.seed) - v.low)) * norm;
            const b = v.low + g * a;
            v.band = 2 * a - v.band;
            v.low = 2 * b - v.low;
            const wind = a * k * p[7] * 0.63;
            const swarm = d.mix(sum * 0.205, center * 0.85, 0.85 * p[2]);
            const sound = d.mix(swarm + wind, d.sine(v.bass), 0.48 * p[3]);
            v.floor += hp * (sound - v.floor);
            const high = sound - v.floor;
            v.dark += (1 - 0.95 * p[5]) * (high - v.dark);
            s.* = d.q31(v.dark / (1 + 0.35 * v.dark * v.dark));
            v.bass = d.wrap(v.bass + step * 0.5);
            v.lfo = d.wrap(v.lfo + 0.47 / d.rate);
        }
    }
};
