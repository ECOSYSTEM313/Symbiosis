const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;

pub fn make(comptime mode: usize) Voice.About {
    return .{
        .name = ([_][]const u8{ "Witch King", "Witch King Velvet", "Witch King Relay", "Witch King Claw" })[mode],
        .what = ([_][]const u8{ "Bass Synth", "Ladder bass", "OTA sub bass", "3320 growl" })[mode],
        .words = "bass synth acid mono lead analog slide witch king rack",
        .patch = Voice.build(.{
            .keys = Part{ .kind = .voices, .row_offset = 1, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 60 }, .{ "LEGATO", 1 } } },
            .osc = Part{ .kind = .dl_source, .row_offset = 1, .set = switch (mode) {
                1 => &.{ .{ "Saw", 56 }, .{ "Pulse", 0 }, .{ "Tri", 42 }, .{ "Sub", 32 } },
                2 => &.{ .{ "Core", 1 }, .{ "Saw", 38 }, .{ "Pulse", 48 }, .{ "Sub", 76 } },
                3 => &.{ .{ "Core", 1 }, .{ "Saw", 80 }, .{ "Pulse", 67 }, .{ "Width", 28 } },
                else => &.{},
            } },
            .env = Part{ .kind = .dl_env, .row_offset = 1, .set = if (mode == 0) &.{} else &.{ .{ "Sweep", 1 }, .{ "Decay", 400 }, .{ "Sustain", if (mode == 1) 58 else 33 }, .{ "Accent", 32 } } },
            .filter = Part{ .kind = .dl_filter, .row_offset = 1, .set = switch (mode) {
                1 => &.{ .{ "Filter", 1 }, .{ "Cutoff", 115 }, .{ "Res", 34 }, .{ "Drive", 57 } },
                2 => &.{ .{ "Filter", 2 }, .{ "Cutoff", 240 }, .{ "Res", 49 }, .{ "Drive", 38 } },
                3 => &.{ .{ "Filter", 3 }, .{ "Cutoff", 290 }, .{ "Res", 63 }, .{ "Drive", 77 } },
                else => &.{},
            } },
        }, .{
            .{ .keys, "Pitch", .osc, "Pitch" }, .{ .keys, "Gate", .env, "Gate" },  .{ .keys, "Velo", .env, "Velo" },
            .{ .keys, "Press", .env, "Touch" }, .{ .keys, "Mod", .filter, "Mod" }, .{ .osc, "Mix", .filter, "In" },
            .{ .env, "Sweep", .filter, "Env" }, .{ .env, "Amp", .filter, "Amp" },  .{ .env, "Accent", .filter, "Accent" },
        }),
    };
}

/// Hold a key for stepped motion. The clock changes accents, not the gate,
/// so releasing the key always closes the VCA.
pub const hive = Voice.About{
    .name = "Witch King Hive",
    .what = "Cellular acid",
    .words = "witch king bass synth mono acid arp generative bode cells matrix",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .row_offset = 1, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 60 }, .{ "LEGATO", 1 } } },
        .clock = Part{ .kind = .b21_clock, .row_offset = 1, .set = &.{.{ "Rate", 71 }} },
        .cells = Part{ .kind = .b21_cells, .row_offset = 1, .set = &.{ .{ "Span", 7 }, .{ "Loop", 16 } } },
        .scale = Part{ .kind = .b21_quant, .row_offset = 1, .set = &.{ .{ "Span", 100 }, .{ "Glide", 54 } } },
        .osc = Part{ .kind = .dl_source, .row_offset = 2 },
        .mix = Part{ .kind = .b21_matrix, .row_offset = 2, .set = &.{.{ "Row 1", 7 }} },
        .env = Part{ .kind = .dl_env, .row_offset = 2 },
        .filter = Part{ .kind = .dl_filter, .row_offset = 2, .set = &.{ .{ "Cutoff", 272 }, .{ "Res", 62 } } },
    }, .{
        .{ .keys, "Gate", .clock, "Reset" }, .{ .clock, "Beat", .cells, "Clock" },
        .{ .cells, "CV", .scale, "In" },     .{ .keys, "Pitch", .scale, "Trans" },
        .{ .scale, "Out", .osc, "Pitch" },   .{ .cells, "Density", .osc, "PWM" },
        .{ .cells, "B", .env, "Hit" },       .{ .keys, "Gate", .env, "Gate" },
        .{ .keys, "Velo", .env, "Velo" },    .{ .keys, "Press", .env, "Touch" },
        .{ .osc, "Saw", .mix, "A" },         .{ .osc, "Pulse", .mix, "B" },
        .{ .osc, "Sub", .mix, "C" },         .{ .osc, "Tri", .mix, "D" },
        .{ .mix, "1", .filter, "In" },       .{ .env, "Sweep", .filter, "Env" },
        .{ .env, "Amp", .filter, "Amp" },    .{ .env, "Accent", .filter, "Accent" },
        .{ .keys, "Mod", .filter, "Mod" },
    }),
};
