//! Clay Pot. An initial hold keeps the skin taut, followed by a squared
//! pitch drop. The faster, shorter rim mode shares the pitch envelope.
const d = @import("dsp.zig");
const ratio = @import("boulder.zig").octaveRatio;

pub const spec = d.Spec{
    .name = "Clay Pot",
    .params = .{ "Root", "Bend", "Hold", "Fall", "Tail", "Rim" },
    .defaults = .{ 61, 25, 12, 56, 54, 50 },
    .shape = "Rim FM",
    .shift = "Rim tune",
    .what = "A pitched drum with a taut attack and a separately tuned rim.",
    .source = "src/protein/library.zig",
};

pub const Voice = struct {
    skin: f32 = 0,
    rim: f32 = 0,
    body_env: f32 = 1,
    rim_env: f32 = 1,
    age: u32 = 0,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const root = step * (25.0 / 261.6256) * ratio(3.8479969 * p[0]);
        const hold: u32 = @intFromFloat(1200 * p[2]);
        const inv_fall = 1 / (240 * ratio(6.906891 * p[3]));
        const length = 30 * ratio(7.058894 * p[4]);
        const body_r = d.decay(length);
        const rim_r = d.decay(length * 0.45);
        const overtone = 1.6133 + p[7] * 1.6;
        for (out) |*q| {
            const left = @max(0, 1 - @as(f32, @floatFromInt(v.age -| hold)) * inv_fall);
            const pitch = root * ratio(left * left * (5 * p[1]));
            const rim = v.rim_env * d.sine(v.rim);
            const skin = v.body_env * d.sine(v.skin + 0.22 * p[6] * rim);
            const rim_gain = @max(0, @min(1, (0.48 - pitch * overtone) * 12.5));
            q.* = d.q31(skin * 0.65 + rim * (0.08 + 0.32 * p[5]) * rim_gain);
            v.skin = d.wrap(v.skin + @min(0.45, pitch));
            v.rim = d.wrap(v.rim + @min(0.48, pitch * overtone));
            v.body_env *= body_r;
            v.rim_env *= rim_r;
            v.age +|= 1;
        }
    }
};
