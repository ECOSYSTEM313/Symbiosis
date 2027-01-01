//! Two courses share a hammer and feed a stereo bridge and resonant body.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Romulus1 Strings",
    .what = "String cabinet",
    .words = "modular strings pluck physical acoustic hammer plate resonator",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 4 }} },
        .strike = Part{ .kind = .rm_strike },
        .a = Part{ .kind = .rm_string },
        .b = Part{ .kind = .rm_string, .set = &.{ .{ "Fine", -8 }, .{ "Pickup", 72 }, .{ "Driver", 11 } } },
        .bridge = Part{ .kind = .rm_bridge, .under = true },
        .body = Part{ .kind = .rm_body, .under = true },
        .env = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 730 }, .{ "SUSTAIN", 76 }, .{ "RELEASE", 530 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{.{ "LEVEL", 65 }} },
    }, .{
        .{ .keys, "Gate", .strike, "Gate" }, .{ .keys, "Velo", .strike, "Velo" }, .{ .keys, "Press", .strike, "Press" }, .{ .keys, "Gate", .env, "Gate" },
        .{ .keys, "Pitch", .a, "Pitch" },    .{ .keys, "Pitch", .b, "Pitch" },    .{ .keys, "Gate", .a, "Gate" },        .{ .keys, "Gate", .b, "Gate" },
        .{ .strike, "Out", .a, "Force" },    .{ .strike, "Out", .b, "Force" },    .{ .a, "Out", .bridge, "A" },          .{ .b, "Out", .bridge, "B" },
        .{ .keys, "Mod", .bridge, "Mix" },   .{ .bridge, "Out", .body, "In" },    .{ .keys, "Mod", .body, "Mix" },       .{ .keys, "Press", .body, "Size" },
        .{ .body, "Out", .amp, "In" },       .{ .env, "Env", .amp, "CV" },        .{ .keys, "Velo", .amp, "Velo" },
    }),
};
