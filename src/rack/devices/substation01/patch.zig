const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{ .name = "Substation 01", .what = "Sub bass", .words = "powertran transcendent british diy ca3046 ca3080 modular", .patch = Voice.build(.{
    .keys = Part{ .kind = .voices, .row_offset = 1, .set = &.{.{ "VOICES", 1 }} },
    .lfo = Part{ .kind = .st_lfo, .row_offset = 1 },
    .env = Part{ .kind = .st_env, .row_offset = 2 },
    .osc = Part{ .kind = .st_osc, .row_offset = 2 },
    .mix = Part{ .kind = .st_mix, .row_offset = 2 },
    .vcf = Part{ .kind = .st_vcf, .row_offset = 2 },
    .vca = Part{ .kind = .st_vca, .row_offset = 2 },
}, .{
    .{ .keys, "Pitch", .osc, "Pitch" },
    .{ .keys, "Gate", .env, "Gate" },
    .{ .keys, "Gate", .lfo, "Reset" },
    .{ .keys, "Pitch", .vcf, "Key" },
    .{ .keys, "Mod", .vcf, "Mod" },
    .{ .env, "Env", .vcf, "Env" },
    .{ .keys, "Press", .vca, "Touch" },
    .{ .keys, "Velo", .vca, "Velo" },
    .{ .env, "Env", .vca, "Env" },
    .{ .vcf, "Out", .vca, "In" },
    .{ .lfo, "Tri", .osc, "PWM" },
    .{ .osc, "Saw", .mix, "Saw" },
    .{ .osc, "Pulse", .mix, "Pulse" },
    .{ .osc, "Sub", .mix, "Sub" },
    .{ .lfo, "Pink", .mix, "Noise" },
    .{ .mix, "Out", .vcf, "In" },
}) };
