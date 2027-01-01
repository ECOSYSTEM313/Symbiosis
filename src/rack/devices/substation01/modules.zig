const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const st_osc = Module.Descriptor{
    .name = "Substation 01 Ramp",
    .what = "Exponential",
    .words = "powertran transcendent british diy ca3046 ca3080 modular st_osc",
    .in = &.{ v.cv("Pitch"), v.cv("PWM"), v.cv("FM") },
    .out = &.{ v.audio("Saw"), v.audio("Pulse"), v.audio("Sub"), v.audio("Tri"), v.cv("Cycle") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.range("Fine", -100, 100, -3),
        v.knob("Width", 46),
        v.range("Glide", 0, 2000, 48),
        v.knob("PWM", 42),
        v.knob("FM", 7),
    },
};
pub const st_lfo = Module.Descriptor{
    .name = "Substation 01 Motor",
    .what = "LFO and hiss",
    .words = "powertran transcendent british diy ca3046 ca3080 modular st_lfo",
    .in = &.{ v.cv("Reset"), v.cv("Rate") },
    .out = &.{ v.cv("Tri"), v.cv("Square"), v.audio("White"), v.audio("Pink") },
    .params = &.{
        v.curved("Rate", 1, 300, 28),
        v.knob("Depth", 57),
        v.knob("Width", 46),
        v.knob("Color", 54),
    },
};
pub const st_env = Module.Descriptor{
    .name = "Substation 01 Strike",
    .what = "RC contour",
    .words = "powertran transcendent british diy ca3046 ca3080 modular st_env",
    .in = &.{ v.cv("Gate"), v.cv("Trig") },
    .out = &.{ v.cv("Env"), v.cv("Inv"), v.cv("End") },
    .params = &.{
        v.curved("Attack", 1, 5000, 3),
        v.curved("Decay", 1, 6000, 224),
        v.knob("Sustain", 44),
        v.curved("Release", 1, 6000, 180),
    },
};
pub const st_mix = Module.Descriptor{
    .name = "Substation 01 Rail",
    .what = "Sub mixer",
    .words = "powertran transcendent british diy ca3046 ca3080 modular st_mix",
    .in = &.{ v.audio("Saw"), v.audio("Pulse"), v.audio("Sub"), v.audio("Noise") },
    .out = &.{v.audio("Out")},
    .params = &.{
        v.knob("Saw", 57),
        v.knob("Pulse", 31),
        v.knob("Sub", 56),
        v.knob("Noise", 4),
    },
};
pub const st_vcf = Module.Descriptor{
    .name = "Substation 01 Weight",
    .what = "Two-pole OTA",
    .words = "powertran transcendent british diy ca3046 ca3080 modular st_vcf",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Key"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("Low"), v.audio("Band"), v.audio("High") },
    .params = &.{
        v.curved("Cutoff", 25, 18000, 350),
        v.knob("Reso", 59),
        v.knob("Drive", 39),
        v.knob("Bass", 68),
        v.range("Depth", -100, 100, 85),
        v.knob("Track", 26),
        v.choice("Mode", &.{ "LP", "BP", "HP" }, 0),
        v.knob("Boost", 27),
    },
};
pub const st_vca = Module.Descriptor{
    .name = "Substation 01 Valve",
    .what = "Gain cell",
    .words = "powertran transcendent british diy ca3046 ca3080 modular st_vca",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Touch"), v.cv("Velo") },
    .out = &.{v.audio("Out")},
    .params = &.{
        v.knob("Bias", 0),
        v.knob("Drive", 52),
        v.range("Skew", -100, 100, 9),
        v.knob("Level", 68),
    },
};
