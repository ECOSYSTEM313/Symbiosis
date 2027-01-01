const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const fx_core = Module.Descriptor{
    .name = "Faraday 1X Core",
    .what = "Heated ramp",
    .words = "faraday formant elektor ota modular fx_core",
    .in = &.{ v.cv("Pitch"), v.cv("FM"), v.cv("PWM") },
    .out = &.{ v.audio("Mix"), v.audio("Saw"), v.audio("Pulse"), v.audio("Tri"), v.audio("Sine") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.range("Fine", -100, 100, 3),
        v.knob("Width", 49),
        v.knob("FM", 12),
        v.knob("Saw", 64),
        v.knob("Pulse", 28),
        v.knob("Tri", 21),
        v.knob("Sine", 12),
    },
};
pub const fx_air = Module.Descriptor{
    .name = "Faraday 1X Air",
    .what = "Triple LFO + noise",
    .words = "faraday formant elektor ota modular fx_air",
    .in = &.{v.cv("Reset")},
    .out = &.{ v.cv("Slow"), v.cv("Mid"), v.cv("Fast"), v.audio("White"), v.audio("Pink") },
    .params = &.{
        v.curved("Slow", 1, 100, 7),
        v.curved("Mid", 1, 200, 36),
        v.curved("Fast", 1, 500, 84),
        v.choice("Shape", &.{ "Sine", "Tri", "Pulse" }, 0),
    },
};
pub const fx_ring = Module.Descriptor{
    .name = "Faraday 1X Bridge",
    .what = "Balanced mixer",
    .words = "faraday formant elektor ota modular fx_ring",
    .in = &.{ v.audio("A"), v.audio("B"), v.audio("C"), v.cv("Depth") },
    .out = &.{ v.audio("Sum"), v.audio("Ring") },
    .params = &.{
        v.knob("A", 78),
        v.knob("B", 18),
        v.knob("C", 5),
        v.knob("Ring", 16),
    },
};
pub const fx_poles = Module.Descriptor{
    .name = "Faraday 1X Poles",
    .what = "OTA cascade",
    .words = "faraday formant elektor ota modular fx_poles",
    .in = &.{ v.audio("In"), v.cv("Sweep"), v.cv("Key"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("Six"), v.audio("Twelve"), v.audio("Eighteen"), v.audio("Full") },
    .params = &.{
        v.curved("Cutoff", 25, 18000, 740),
        v.knob("Reso", 51),
        v.knob("Drive", 42),
        v.choice("Slope", &.{ "6dB", "12dB", "18dB", "24dB" }, 3),
        v.range("Depth", -100, 100, 64),
        v.knob("Track", 45),
    },
};
pub const fx_modes = Module.Descriptor{
    .name = "Faraday 1X Vowels",
    .what = "Resonator bank",
    .words = "faraday formant elektor ota modular fx_modes",
    .in = &.{ v.audio("In"), v.cv("Shift") },
    .out = &.{ v.audio("Out"), v.audio("Low"), v.audio("Band"), v.audio("High"), v.audio("Notch") },
    .params = &.{
        v.curved("Low", 80, 1500, 310),
        v.curved("Mid", 200, 4000, 1120),
        v.curved("High", 700, 9600, 2960),
        v.knob("Reso", 49),
        v.knob("Bass", 49),
        v.knob("Body", 58),
        v.knob("Air", 32),
        v.knob("Wet", 43),
    },
};
pub const fx_env = Module.Descriptor{
    .name = "Faraday 1X Contour",
    .what = "RC envelope",
    .words = "faraday formant elektor ota modular fx_env",
    .in = &.{ v.cv("Gate"), v.cv("Retrig") },
    .out = &.{ v.cv("Env"), v.cv("Invert"), v.cv("End") },
    .params = &.{
        v.curved("Attack", 1, 5000, 12),
        v.curved("Decay", 2, 5000, 360),
        v.knob("Sustain", 63),
        v.curved("Release", 2, 6000, 290),
    },
};
pub const fx_gain = Module.Descriptor{
    .name = "Faraday 1X Cell",
    .what = "OTA amplifier",
    .words = "faraday formant elektor ota modular fx_gain",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Touch"), v.cv("Velo") },
    .out = &.{v.audio("Out")},
    .params = &.{
        v.knob("Bias", 0),
        v.knob("Drive", 29),
        v.choice("Curve", &.{ "Lin", "Log" }, 0),
        v.knob("Level", 72),
    },
};
