const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
const build = Voice.build;

pub const patch = Voice.About{ .name = "Fons4", .what = "Pin matrix synth", .words = "ems vcs3 vcs 3 vc3 synthi pinboard joystick", .patch = build(.{
    .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 1 }} },
    .core = Part{ .kind = .fons4, .under = true },
}, .{
    .{ .keys, "Pitch", .core, "Pitch" }, .{ .keys, "Gate", .core, "Gate" }, .{ .keys, "Velo", .core, "Velo" }, .{ .keys, "Press", .core, "Press" },
}) };
