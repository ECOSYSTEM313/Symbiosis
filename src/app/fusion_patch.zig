//! The sequencer shapes the spectrum. Pitch stays under keyboard control.
const Voice = @import("voice.zig");
const Part = Voice.Part;
pub const patch = Voice.About{
    .name = "Polyfusion 2000",
    .what = "Modular cabinet",
    .words = "polyfusion system 2000 series 2004 analog formant 2040",
    .patch = Voice.build(.{
        .keys = Part{ .kind = .voices, .set = &.{.{ "VOICES", 4 }} },
        .seq = Part{ .kind = .pf2040, .set = &.{ .{ "V1", 12 }, .{ "V2", 31 }, .{ "V3", -18 }, .{ "V4", 58 }, .{ "V5", 8 }, .{ "V6", -47 }, .{ "V7", 66 }, .{ "V8", 17 }, .{ "V9", -22 }, .{ "V10", 43 }, .{ "V11", -14 }, .{ "V12", 27 }, .{ "V13", 23 }, .{ "V14", 8 }, .{ "V15", 60 }, .{ "V16", -35 } } },
        .noise = Part{ .kind = .pf2002 },
        .hold = Part{ .kind = .pf2048, .set = &.{ .{ "Scale A", 14 }, .{ "Scale B", 18 } } },
        .env = Part{ .kind = .pf2046, .set = &.{.{ "Delay B", 65 }} },
        .a = Part{ .kind = .pf2004, .under = true },
        .b = Part{ .kind = .pf2004, .under = true, .set = &.{ .{ "Range", 1 }, .{ "Fine", 86 }, .{ "Core", 1 } } },
        .ring = Part{ .kind = .pf2012, .under = true },
        .mix = Part{ .kind = .pf2080, .under = true },
        .low = Part{ .kind = .pf2020, .under = true },
        .mouth = Part{ .kind = .pf2030, .under = true },
        .amp = Part{ .kind = .pf2010, .under = true },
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
        .{ .env, "B", .amp, "CV2" },
    }),
};
