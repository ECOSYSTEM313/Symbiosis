//! Original Behringer K-2 quick start guide, Controls 1–21, 24–33,
//! 35 and 73–77. https://mediadl.musictribe.com/media/PLM/data/docs/P0DN7/K-2_QSG_WW.pdf#page=11
//! Local knob positions only. Initials describe a single-oscillator starting
//! point, not a factory preset or values read back from the instrument.
const Row = @import("analog_synth.zig").Row;

pub const k2 = [_]Row{
    .{ .title = "VCO MIX", .slots = .{
        .{ .name = "VCO 1 wave", .choices = &.{ "Triangle", "Reverse saw", "Pulse", "Noise" }, .initial = 1 },
        .{ .name = "VCO 1 PW" },
        .{ .name = "VCO 1 scale", .choices = &.{ "32'", "16'", "8'", "4'" }, .initial = 2 },
        .{ .name = "VCO 1 level", .initial = 70 },
        .{ .name = "VCO 2 wave", .choices = &.{ "Reverse saw", "Square", "Narrow pulse", "Ring" } },
        .{ .name = "VCO 2 pitch", .initial = 50 },
        .{ .name = "VCO 2 scale", .choices = &.{ "16'", "8'", "4'", "2'" }, .initial = 1 },
        .{ .name = "VCO 2 level" },
    } },
    .{ .title = "FILTERS", .slots = .{
        .{ .name = "HP cutoff" },
        .{ .name = "HP peak" },
        .{ .name = "HP MG/T.EXT" },
        .{ .name = "HP EG2/EXT" },
        .{ .name = "LP cutoff", .initial = 100 },
        .{ .name = "LP peak" },
        .{ .name = "LP MG/T.EXT" },
        .{ .name = "LP EG2/EXT" },
    } },
    .{ .title = "MOD + CTRL", .slots = .{
        .{ .name = "Portamento" },
        .{ .name = "Master tune", .initial = 50 },
        .{ .name = "VCO MG/T.EXT" },
        .{ .name = "VCO EG1/EXT" },
        .{ .name = "MG waveform", .initial = 50 },
        .{ .name = "MG frequency", .initial = 50 },
        .{ .name = "Filter 1/2", .choices = &.{ "1", "2" } },
        .{ .name = "Volume", .initial = 20 },
    } },
    .{ .title = "ENVELOPES", .slots = .{
        .{ .name = "EG 1 delay" },
        .{ .name = "EG 1 attack" },
        .{ .name = "EG 1 release" },
        .{ .name = "EG 2 hold" },
        .{ .name = "EG 2 attack" },
        .{ .name = "EG 2 decay" },
        .{ .name = "EG 2 sustain", .initial = 100 },
        .{ .name = "EG 2 release" },
    } },
    .{ .title = "EXT SIGNAL", .slots = .{
        .{ .name = "Signal level" },
        .{ .name = "Low cut freq" },
        .{ .name = "High cut freq", .initial = 100 },
        .{ .name = "CV adjust", .initial = 50 },
        .{ .name = "Threshold", .initial = 50 },
        .{},
        .{},
        .{},
    } },
};
