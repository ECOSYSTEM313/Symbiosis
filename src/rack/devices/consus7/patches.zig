//! The sequencer shapes the spectrum. Pitch stays under keyboard control.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Consus7",
    .what = "Modular cabinet",
    .words = "polyfusion system 2000 series 2004 analog formant 2040",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 4 }} },
        .seq = Part{ .kind = .consus7_stage, .set = &.{ .{ "V1", 12 }, .{ "V2", 31 }, .{ "V3", -18 }, .{ "V4", 58 }, .{ "V5", 8 }, .{ "V6", -47 }, .{ "V7", 66 }, .{ "V8", 17 }, .{ "V9", -22 }, .{ "V10", 43 }, .{ "V11", -14 }, .{ "V12", 27 }, .{ "V13", 23 }, .{ "V14", 8 }, .{ "V15", 60 }, .{ "V16", -35 } } },
        .noise = Part{ .kind = .consus7_random },
        .hold = Part{ .kind = .consus7_hold, .set = &.{ .{ "Scale A", 14 }, .{ "Scale B", 18 } } },
        .env = Part{ .kind = .consus7_contour, .set = &.{.{ "Delay B", 65 }} },
        .a = Part{ .kind = .consus7_vco, .under = true },
        .b = Part{ .kind = .consus7_vco, .under = true, .set = &.{ .{ "Range", 1 }, .{ "Fine", 86 }, .{ "Core", 1 } } },
        .ring = Part{ .kind = .consus7_ring, .under = true },
        .mix = Part{ .kind = .consus7_mixer, .under = true },
        .low = Part{ .kind = .consus7_lpf, .under = true },
        .mouth = Part{ .kind = .consus7_formant, .under = true },
        .amp = Part{ .kind = .consus7_vca, .under = true },
    }, .{
        .{ .keys, "Pitch", .a, "Pitch" },    .{ .keys, "Pitch", .b, "Pitch" },
        .{ .keys, "Gate", .seq, "Run" },     .{ .keys, "Gate", .env, "Gate1" },
        .{ .seq, "Value", .mouth, "Sweep" }, .{ .seq, "Gate", .hold, "Trig1" },
        .{ .seq, "Gate", .hold, "Trig2" },   .{ .noise, "Infra", .hold, "In1" },
        .{ .seq, "Value", .hold, "In2" },    .{ .hold, "A", .low, "Res" },
        .{ .hold, "B", .b, "PWM" },          .{ .a, "Saw", .mix, "A" },
        .{ .b, "Pulse", .mix, "B" },         .{ .noise, "Pink", .mix, "D" },
        .{ .a, "Sine", .ring, "X1" },        .{ .b, "Tri", .ring, "Y1" },
        .{ .ring, "A", .mix, "C" },          .{ .mix, "Out", .low, "In" },
        .{ .mix, "Out", .mouth, "In" },      .{ .low, "Out", .amp, "A" },
        .{ .mouth, "Out", .amp, "B" },       .{ .env, "A", .amp, "CV1" },
        .{ .env, "B", .amp, "CV2" },         .{ .keys, "Press", .mouth, "Sweep" },
    }),
};
