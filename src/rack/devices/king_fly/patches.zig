const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const king_fly = Voice.About{ .name = "King Fly", .what = "CMOS mono rack", .words = "king fly edp wasp gnat kobol monosynth hornet house bee ant", .patch = Voice.build(.{
    .keys = Part{ .under = true, .kind = .voices, .set = &.{.{ "VOICES", 1 }} },
    .hornet = Part{ .under = true, .kind = .kf_hornet },
    .house = Part{ .under = true, .kind = .kf_house },
    .bee = Part{ .under = true, .kind = .kf_bee },
    .ant = Part{ .under = true, .kind = .kf_ant },
}, .{
    .{ .keys, "Pitch", .hornet, "Pitch" },
    .{ .keys, "Gate", .hornet, "Gate" },
    .{ .keys, "Velo", .hornet, "Velo" },
    .{ .keys, "Mod", .hornet, "Mod" },
    .{ .keys, "Press", .hornet, "Touch" },
    .{ .keys, "Pitch", .house, "Pitch" },
    .{ .keys, "Gate", .house, "Gate" },
    .{ .keys, "Velo", .house, "Velo" },
    .{ .keys, "Mod", .house, "Mod" },
    .{ .keys, "Press", .house, "Touch" },
    .{ .hornet, "Out", .house, "Bus" },
    .{ .keys, "Pitch", .bee, "Pitch" },
    .{ .keys, "Gate", .bee, "Gate" },
    .{ .keys, "Velo", .bee, "Velo" },
    .{ .keys, "Mod", .bee, "Mod" },
    .{ .keys, "Press", .bee, "Touch" },
    .{ .house, "Out", .bee, "Bus" },
    .{ .keys, "Pitch", .ant, "Pitch" },
    .{ .keys, "Gate", .ant, "Gate" },
    .{ .keys, "Velo", .ant, "Velo" },
    .{ .keys, "Mod", .ant, "Mod" },
    .{ .keys, "Press", .ant, "Touch" },
    .{ .bee, "Out", .ant, "Bus" },
}) };
pub const kf_hornet = Voice.About{ .name = "King Fly Hornet", .what = "CMOS mono rack", .words = "king fly edp wasp gnat kobol monosynth", .patch = Voice.build(.{
    .keys = Part{ .under = true, .kind = .voices, .set = &.{.{ "VOICES", 1 }} },
    .hornet = Part{ .under = true, .kind = .kf_hornet },
}, .{
    .{ .keys, "Pitch", .hornet, "Pitch" },
    .{ .keys, "Gate", .hornet, "Gate" },
    .{ .keys, "Velo", .hornet, "Velo" },
    .{ .keys, "Mod", .hornet, "Mod" },
    .{ .keys, "Press", .hornet, "Touch" },
}) };
pub const kf_house = Voice.About{ .name = "King Fly House Fly", .what = "CMOS mono rack", .words = "king fly edp wasp gnat kobol monosynth", .patch = Voice.build(.{
    .keys = Part{ .under = true, .kind = .voices, .set = &.{.{ "VOICES", 1 }} },
    .house = Part{ .under = true, .kind = .kf_house, .set = &.{.{ "Level", 75 }} },
}, .{
    .{ .keys, "Pitch", .house, "Pitch" },
    .{ .keys, "Gate", .house, "Gate" },
    .{ .keys, "Velo", .house, "Velo" },
    .{ .keys, "Mod", .house, "Mod" },
    .{ .keys, "Press", .house, "Touch" },
}) };
pub const kf_bee = Voice.About{ .name = "King Fly Bee", .what = "CMOS mono rack", .words = "king fly edp wasp gnat kobol monosynth", .patch = Voice.build(.{
    .keys = Part{ .under = true, .kind = .voices, .set = &.{.{ "VOICES", 1 }} },
    .bee = Part{ .under = true, .kind = .kf_bee },
}, .{
    .{ .keys, "Pitch", .bee, "Pitch" },
    .{ .keys, "Gate", .bee, "Gate" },
    .{ .keys, "Velo", .bee, "Velo" },
    .{ .keys, "Mod", .bee, "Mod" },
    .{ .keys, "Press", .bee, "Touch" },
}) };
pub const kf_ant = Voice.About{ .name = "King Fly Ant", .what = "CMOS mono rack", .words = "king fly edp wasp gnat kobol monosynth", .patch = Voice.build(.{
    .keys = Part{ .under = true, .kind = .voices, .set = &.{.{ "VOICES", 1 }} },
    .ant = Part{ .under = true, .kind = .kf_ant },
}, .{
    .{ .keys, "Pitch", .ant, "Pitch" },
    .{ .keys, "Gate", .ant, "Gate" },
    .{ .keys, "Velo", .ant, "Velo" },
    .{ .keys, "Mod", .ant, "Mod" },
    .{ .keys, "Press", .ant, "Touch" },
}) };
