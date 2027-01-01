const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const ve_core = Module.Descriptor{
    .name = "VIDAR E1 Prism",
    .what = "Variable oscillator",
    .words = "vidar serge surge west coast norton modular ve_core",
    .in = &.{ v.cv("Pitch"), v.cv("FM"), v.cv("Shape") },
    .out = &.{ v.audio("Out"), v.audio("Sine"), v.audio("Tri"), v.audio("Pulse"), v.audio("Saw") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.range("Fine", -100, 100, 0),
        v.knob("Index", 18),
        v.knob("Shape", 30),
    },
};
pub const ve_slope = Module.Descriptor{
    .name = "VIDAR E1 Slope",
    .what = "Dual function",
    .words = "vidar serge surge west coast norton modular ve_slope",
    .in = &.{ v.cv("Gate"), v.cv("A"), v.cv("B"), v.cv("Trig"), v.cv("Rate") },
    .out = &.{ v.cv("A"), v.cv("B"), v.cv("EndA"), v.cv("EndB") },
    .params = &.{
        v.curved("RiseA", 1, 6000, 10),
        v.curved("FallA", 1, 6000, 350),
        v.choice("ModeA", &.{ "Gate", "Cycle", "Slew", "Trig" }, 0),
        v.range("BendA", -100, 100, 26),
        v.curved("RiseB", 1, 6000, 413),
        v.curved("FallB", 1, 6000, 652),
        v.choice("ModeB", &.{ "Gate", "Cycle", "Slew", "Trig" }, 1),
        v.range("BendB", -100, 100, -32),
    },
};
pub const ve_step = Module.Descriptor{
    .name = "VIDAR E1 Steps",
    .what = "Smooth and held",
    .words = "vidar serge surge west coast norton modular ve_step",
    .in = &.{ v.cv("In"), v.cv("Clock"), v.cv("Hold") },
    .out = &.{ v.cv("Smooth"), v.cv("Step"), v.cv("Diff"), v.audio("Noise") },
    .params = &.{
        v.curved("Slew", 1, 4000, 250),
        v.curved("Rate", 1, 600, 41),
        v.range("Steps", 0, 24, 7),
        v.knob("Span", 52),
    },
};
pub const ve_math = Module.Descriptor{
    .name = "VIDAR E1 Vector",
    .what = "Dual processor",
    .words = "vidar serge surge west coast norton modular ve_math",
    .in = &.{ v.cv("A"), v.cv("B"), v.cv("C"), v.cv("D") },
    .out = &.{ v.cv("X"), v.cv("Y"), v.cv("Sum"), v.cv("Diff") },
    .params = &.{
        v.range("A", -100, 100, 48),
        v.range("B", -100, 100, 26),
        v.range("C", -100, 100, 68),
        v.range("D", -100, 100, 64),
        v.range("BiasX", -100, 100, 0),
        v.range("BiasY", -100, 100, 0),
    },
};
pub const ve_fold = Module.Descriptor{
    .name = "VIDAR E1 Mirrors",
    .what = "Triple folder",
    .words = "vidar serge surge west coast norton modular ve_fold",
    .in = &.{ v.audio("In"), v.audio("Carrier"), v.cv("Fold"), v.cv("Sym") },
    .out = &.{ v.audio("Out"), v.audio("First"), v.audio("Second"), v.audio("Ring") },
    .params = &.{
        v.knob("Drive", 38),
        v.range("Bias", -100, 100, 3),
        v.choice("Stage", &.{ "One", "Two", "Three" }, 2),
        v.knob("Ring", 12),
    },
};
pub const ve_q = Module.Descriptor{
    .name = "VIDAR E1 Orbit",
    .what = "Variable Q",
    .words = "vidar serge surge west coast norton modular ve_q",
    .in = &.{ v.audio("In"), v.cv("Freq"), v.cv("Q"), v.cv("Ping") },
    .out = &.{ v.audio("Out"), v.audio("Low"), v.audio("Band"), v.audio("High"), v.audio("Notch") },
    .params = &.{
        v.curved("Freq", 25, 18000, 1150),
        v.knob("Q", 52),
        v.choice("Mode", &.{ "Low", "Band", "High", "Notch" }, 0),
        v.range("Depth", -100, 100, 56),
    },
};
pub const ve_phase = Module.Descriptor{
    .name = "VIDAR E1 Halo",
    .what = "All-pass chain",
    .words = "vidar serge surge west coast norton modular ve_phase",
    .in = &.{ v.audio("In"), v.cv("Sweep") },
    .out = &.{ v.audio("Out"), v.audio("Shift") },
    .params = &.{
        v.curved("Center", 50, 8000, 710),
        v.knob("Depth", 65),
        v.range("Return", -90, 90, 29),
        v.knob("Wet", 42),
    },
};
pub const ve_gain = Module.Descriptor{
    .name = "VIDAR E1 Gate",
    .what = "Dynamic gate",
    .words = "vidar serge surge west coast norton modular ve_gain",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Touch"), v.cv("Velo") },
    .out = &.{v.audio("Out")},
    .params = &.{
        v.knob("Bias", 0),
        v.knob("Color", 68),
        v.choice("Curve", &.{ "Lin", "Log" }, 0),
        v.knob("Level", 67),
    },
};
