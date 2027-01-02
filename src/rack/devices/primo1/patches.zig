const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Primo1",
    .what = "Capacitor cabinet",
    .words = "primo1 analog ujt linear oscillator",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 4 }} },
        .a = Part{ .kind = .pr_core },
        .b = Part{ .kind = .pr_core, .set = &.{ .{ "Fine", 8 }, .{ "Shape", 74 }, .{ "Width", 36 } } },
        .mix = Part{ .kind = .pr_mix, .under = true },
        .filter = Part{ .kind = .pr_filter, .under = true },
        .env = Part{ .kind = .pr_env, .under = true },
        .amp = Part{ .kind = .pr_amp, .under = true },
    }, .{
        .{ .keys, "Pitch", .a, "Pitch" },
        .{ .keys, "Pitch", .b, "Pitch" },
        .{ .keys, "Mod", .b, "PWM" },
        .{ .a, "Out", .mix, "A" },
        .{ .b, "Out", .mix, "B" },
        .{ .keys, "Mod", .mix, "Ring" },
        .{ .mix, "Out", .filter, "In" },
        .{ .keys, "Pitch", .filter, "Pitch" },
        .{ .keys, "Press", .filter, "Touch" },
        .{ .keys, "Gate", .env, "Gate" },
        .{ .keys, "Velo", .env, "Velo" },
        .{ .keys, "Press", .env, "Touch" },
        .{ .env, "Env", .filter, "Sweep" },
        .{ .filter, "Out", .amp, "In" },
        .{ .env, "Env", .amp, "CV" },
    }),
};
