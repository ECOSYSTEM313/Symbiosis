//! Two free-running Arc cores with a clocked timbre lane.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Minerva1",
    .what = "Relay cabinet",
    .words = "electrocomp eml modular relay sample hold triangle",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 4 }} },
        .memory = Part{ .kind = .mn_memory },
        .a = Part{ .kind = .mn_core },
        .b = Part{ .kind = .mn_core, .set = &.{ .{ "Fine", 6 }, .{ "Color", 34 }, .{ "Skew", -8 } } },
        .relay = Part{ .kind = .mn_relay, .under = true },
        .filter = Part{ .kind = .mn_filter, .under = true },
        .env = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", 16 }, .{ "DECAY", 420 }, .{ "SUSTAIN", 65 }, .{ "RELEASE", 320 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{.{ "LEVEL", 58 }} },
    }, .{
        .{ .keys, "Gate", .memory, "Gate" },    .{ .keys, "Gate", .env, "Gate" },     .{ .keys, "Pitch", .a, "Pitch" },      .{ .keys, "Pitch", .b, "Pitch" },
        .{ .memory, "Step", .a, "Color" },      .{ .memory, "Held", .b, "Color" },    .{ .a, "Out", .relay, "A" },           .{ .b, "Out", .relay, "B" },
        .{ .keys, "Mod", .relay, "Ring" },      .{ .relay, "Out", .filter, "In" },    .{ .keys, "Pitch", .filter, "Pitch" }, .{ .env, "Env", .filter, "Cutoff" },
        .{ .keys, "Press", .filter, "Cutoff" }, .{ .memory, "LFO", .filter, "Mode" }, .{ .filter, "Out", .amp, "In" },       .{ .env, "Env", .amp, "CV" },
        .{ .keys, "Velo", .amp, "Velo" },
    }),
};
