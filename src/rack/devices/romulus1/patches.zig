//! Two independent delayed contours and two 4x2 matrices expose sixteen CV depths.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Romulus1",
    .what = "Twin analog filters",
    .words = "e-mu emu modular saw transient generator ladder ota multimode",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 4 }} },
        .ampEnv = Part{ .kind = .rm_contour },
        .sweep = Part{ .kind = .rm_contour, .set = &.{ .{ "Delay", 28 }, .{ "Attack", 116 }, .{ "Decay", 780 }, .{ "Sustain", 39 } } },
        .motion = Part{ .kind = .rm_bus, .set = &.{ .{ "AX", 31 }, .{ "BX", 22 }, .{ "BY", 8 }, .{ "CY", -12 }, .{ "DY", 46 } } },
        .a = Part{ .kind = .rm_saw },
        .b = Part{ .kind = .rm_saw, .set = &.{ .{ "Fine", 7 }, .{ "Saw", 15 }, .{ "Pulse", 68 }, .{ "Triangle", 29 }, .{ "Width", 32 } } },
        .mix = Part{ .kind = .rm_sum, .under = true },
        .matrix = Part{ .kind = .rm_bus, .under = true, .set = &.{ .{ "AX", 78 }, .{ "BX", 26 }, .{ "CX", 20 }, .{ "DX", 1 }, .{ "BY", 65 }, .{ "CY", 21 } } },
        .poles = Part{ .kind = .rm_poles, .under = true },
        .modes = Part{ .kind = .rm_modes, .under = true },
        .cell = Part{ .kind = .rm_gain, .under = true },
    }, .{
        .{ .keys, "Gate", .ampEnv, "Gate" },  .{ .keys, "Velo", .ampEnv, "Velo" }, .{ .keys, "Gate", .sweep, "Gate" }, .{ .keys, "Velo", .sweep, "Velo" },
        .{ .sweep, "Env", .motion, "A" },     .{ .keys, "Mod", .motion, "B" },     .{ .keys, "Velo", .motion, "C" },   .{ .keys, "Press", .motion, "D" },
        .{ .keys, "Pitch", .a, "Pitch" },     .{ .keys, "Pitch", .b, "Pitch" },    .{ .keys, "Gate", .a, "Gate" },     .{ .keys, "Gate", .b, "Gate" },
        .{ .motion, "X", .a, "PWM" },         .{ .motion, "Y", .b, "PWM" },        .{ .a, "Out", .mix, "A" },          .{ .b, "Out", .mix, "B" },
        .{ .a, "Sine", .mix, "C" },           .{ .sweep, "Env", .matrix, "A" },    .{ .keys, "Mod", .matrix, "B" },    .{ .keys, "Press", .matrix, "C" },
        .{ .b, "Tri", .matrix, "D" },         .{ .mix, "Out", .poles, "In" },      .{ .mix, "Out", .modes, "In" },     .{ .keys, "Pitch", .poles, "Pitch" },
        .{ .keys, "Pitch", .modes, "Pitch" }, .{ .matrix, "X", .poles, "Sweep" },  .{ .matrix, "X", .modes, "Sweep" }, .{ .matrix, "Y", .poles, "Reso" },
        .{ .poles, "Out", .cell, "A" },       .{ .modes, "Out", .cell, "B" },      .{ .ampEnv, "Env", .cell, "Env" },  .{ .matrix, "Y", .cell, "Blend" },
    }),
};
