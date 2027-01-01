//! Manual panel positions, with editable starting points for a simple patch.
//! Continuous values describe knob or slider travel as a percentage.
//! CAT Quick Start Guide v4 pp. 14–17 and KOBOL EXPANDER v2 pp. 24–27.
//! https://cdn-media.empowertribe.com/6c16b8be2ce943c1b752376f0c35479b/QSG_BE_0718-AAH_CAT_WW.pdf#page=8
//! https://cdn-media.empowertribe.com/3c8cdd6dd5414872b4d0a5e729092ffd/QSG_BE_0718-ABY_KOBOL-EXPANDER_WW.pdf#page=13
const Row = @import("analog_synth.zig").Row;

pub const cat = [_]Row{
    .{ .title = "KEYS / LFO", .slots = .{
        .{ .name = "Pitch bend", .initial = 50 },
        .{ .name = "Octave shift", .choices = &.{ "+2", "0", "-2" }, .initial = 1 },
        .{ .name = "Glide" },
        .{ .name = "LFO freq", .initial = 45 },
        .{ .name = "LFO delay" },
        .{ .name = "Sample + hold", .choices = &.{ "VCO 1", "Noise" }, .initial = 1 },
        .{ .name = "ADSR repeat", .choices = &.{ "Gated", "Off", "Auto" }, .initial = 1 },
        .{},
    } },
    .{ .title = "OSCILLATORS", .slots = .{
        .{ .name = "VCO 1 fine", .initial = 50 },
        .{ .name = "VCO 1 coarse", .initial = 50 },
        .{ .name = "VCO 1 keys", .choices = &.{ "Poly", "Off", "Mono" }, .initial = 2 },
        .{ .name = "PW source", .choices = &.{ "Sine", "ADSR", "DC" }, .initial = 2 },
        .{ .name = "Pulse width" },
        .{ .name = "VCO 2 fine", .initial = 50 },
        .{ .name = "Sync", .choices = &.{ "Mode A", "Off", "Mode B" }, .initial = 1 },
        .{ .name = "VCO 1 audio", .choices = &.{ "On", "Off" } },
    } },
    .{ .title = "AUDIO LEVEL", .slots = .{
        .{ .name = "VCO 1 sub" },
        .{ .name = "VCO 1 saw", .initial = 65 },
        .{ .name = "VCO 1 tri" },
        .{ .name = "VCO 1 pulse" },
        .{ .name = "VCO 2 sub" },
        .{ .name = "VCO 2 square", .initial = 35 },
        .{ .name = "VCO 2 saw" },
        .{ .name = "Noise level" },
    } },
    .{ .title = "VCO MOD", .slots = .{
        .{ .name = "VCO 1 src A", .choices = &.{ "Sine", "Square", "S+H" } },
        .{ .name = "VCO 1 depth A" },
        .{ .name = "VCO 1 src B", .choices = &.{ "ADSR", "AR", "VCO 2" } },
        .{ .name = "VCO 1 depth B" },
        .{ .name = "VCO 2 src A", .choices = &.{ "Sine", "Square", "S+H" } },
        .{ .name = "VCO 2 depth A" },
        .{ .name = "VCO 2 src B", .choices = &.{ "ADSR", "AR", "VCO 1" } },
        .{ .name = "VCO 2 depth B" },
    } },
    .{ .title = "VCF", .slots = .{
        .{ .name = "Cutoff Fc", .initial = 65 },
        .{ .name = "Resonance Q", .initial = 10 },
        .{ .name = "Keyboard ctrl", .initial = 40 },
        .{ .name = "Source A", .choices = &.{ "Sine", "Square", "S+H" } },
        .{ .name = "Depth A" },
        .{ .name = "Source B", .choices = &.{ "ADSR", "AR", "VCO 1" } },
        .{ .name = "Depth B", .initial = 20 },
        .{},
    } },
    .{ .title = "EG / VCA", .slots = .{
        .{ .name = "ADSR attack", .initial = 3 },
        .{ .name = "ADSR decay", .initial = 25 },
        .{ .name = "ADSR sustain", .initial = 65 },
        .{ .name = "ADSR release", .initial = 18 },
        .{ .name = "AR attack", .initial = 3 },
        .{ .name = "AR release", .initial = 18 },
        .{ .name = "VCA source", .choices = &.{ "ADSR", "AR", "Bypass" } },
        .{ .name = "Volume", .initial = 25 },
    } },
};

pub const kobol = [_]Row{
    .{ .title = "OSCILLATORS", .slots = .{
        .{ .name = "Tune", .initial = 50 },
        .{ .name = "VCO 1 freq", .initial = 50 },
        .{ .name = "VCO 1 wave", .initial = 40 },
        .{ .name = "VCO 1 volume", .initial = 65 },
        .{ .name = "VCO 2 beat", .initial = 50 },
        .{ .name = "VCO 2 freq", .initial = 50 },
        .{ .name = "VCO 2 wave", .initial = 65 },
        .{ .name = "VCO 2 volume", .initial = 40 },
    } },
    .{ .title = "MODULATION", .slots = .{
        .{ .name = "LFO rate", .initial = 45 },
        .{ .name = "LFO volume" },
        .{ .name = "LFO wave", .choices = &.{ "Square", "Triangle" }, .initial = 1 },
        .{ .name = "VCO 1 mod", .choices = &.{ "On", "Off" } },
        .{ .name = "Synchro", .choices = &.{ "Off", "On" } },
        .{ .name = "PWM source", .choices = &.{ "LFO", "Both", "ADS" } },
        .{ .name = "Noise", .choices = &.{ "White", "Pink" } },
        .{},
    } },
    .{ .title = "VCF / ADS 2", .slots = .{
        .{ .name = "VCF freq", .initial = 65 },
        .{ .name = "Resonance", .initial = 10 },
        .{ .name = "Keyb ctrl", .initial = 50 },
        .{ .name = "ADS control", .initial = 65 },
        .{ .name = "Attack", .initial = 5 },
        .{ .name = "Decay", .initial = 35 },
        .{ .name = "Sustain", .initial = 50 },
        .{},
    } },
    .{ .title = "VCA / ADS 1", .slots = .{
        .{ .name = "Attack", .initial = 3 },
        .{ .name = "Decay", .initial = 25 },
        .{ .name = "Sustain", .initial = 70 },
        .{ .name = "Decay off", .choices = &.{ "Normal", "Off" } },
        .{ .name = "Volume", .initial = 25 },
        .{ .name = "In 1 gain" },
        .{ .name = "Out gain" },
        .{},
    } },
};
