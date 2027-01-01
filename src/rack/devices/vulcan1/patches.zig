//! Three sources plus a sub oscillator. The motion lanes change timbre, never pitch.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Vulcan1",
    .what = "Vector modular",
    .words = "vulcan1 poly modular vector wave sequence folding fm analog ensemble pad",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 6 }} },
        .motion = Part{ .kind = .vu_motion },
        .core = Part{ .kind = .vu_core },
        .fm = Part{ .kind = .vu_phase },
        .wave = Part{ .kind = .vu_wave },
        .mix = Part{ .kind = .vu_vector, .under = true },
        .fold = Part{ .kind = .vu_fold, .under = true },
        .filter = Part{ .kind = .vu_twin, .under = true },
        .amp = Part{ .kind = .vu_gate, .under = true },
        .fx = Part{ .kind = .vu_cloud, .under = true, .set = &.{.{ "Level", 36 }} },
    }, .{
        .{ .keys, "Gate", .motion, "Gate" },   .{ .keys, "Pitch", .core, "Pitch" },   .{ .keys, "Pitch", .fm, "Pitch" },    .{ .keys, "Pitch", .wave, "Pitch" },
        .{ .motion, "Orbit", .core, "PWM" },   .{ .motion, "Chance", .fm, "Index" },  .{ .motion, "Step", .wave, "Step" },  .{ .keys, "Mod", .wave, "Scan" },
        .{ .core, "Out", .mix, "A" },          .{ .fm, "Out", .mix, "B" },            .{ .wave, "Out", .mix, "C" },         .{ .core, "Sub", .mix, "D" },
        .{ .motion, "Orbit", .mix, "X" },      .{ .motion, "Chance", .mix, "Y" },     .{ .keys, "Mod", .mix, "Y" },         .{ .mix, "Out", .fold, "In" },
        .{ .fm, "Branch", .fold, "Ring" },     .{ .keys, "Press", .fold, "Drive" },   .{ .fold, "Out", .filter, "In" },     .{ .motion, "Orbit", .filter, "Sweep" },
        .{ .keys, "Pitch", .filter, "Pitch" }, .{ .fold, "Follow", .filter, "Edge" }, .{ .filter, "Out", .amp, "In" },      .{ .keys, "Gate", .amp, "Gate" },
        .{ .keys, "Velo", .amp, "Velo" },      .{ .amp, "Out", .fx, "In" },           .{ .motion, "Chance", .fx, "Width" },
    }),
};
