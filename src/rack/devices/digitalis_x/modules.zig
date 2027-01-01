const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const dx_osc = Module.Descriptor{
    .name = "Digitalis X Apex",
    .what = "Triangle core",
    .words = "digisound british diy curtis cem3340 cem3320 modular dx_osc",
    .in = &.{ v.cv("Pitch"), v.cv("Sync"), v.cv("PWM"), v.audio("FM") },
    .out = &.{ v.audio("Tri"), v.audio("Saw"), v.audio("Pulse"), v.audio("Sine"), v.cv("Cycle") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.range("Fine", -100, 100, 0),
        v.knob("Width", 48),
        v.knob("PWM", 32),
        v.knob("FM", 7),
        v.choice("Sync", &.{ "Free", "Soft", "Hard" }, 0),
    },
};
pub const dx_lfo = Module.Descriptor{
    .name = "Digitalis X Rotor",
    .what = "Quadrature",
    .words = "digisound british diy curtis cem3340 cem3320 modular dx_lfo",
    .in = &.{ v.cv("Reset"), v.cv("Rate") },
    .out = &.{ v.cv("Sin"), v.cv("Cos"), v.cv("Tri"), v.cv("Pulse") },
    .params = &.{
        v.curved("Rate", 1, 300, 17),
        v.knob("Depth", 68),
        v.range("Phase", 0, 359, 0),
        v.knob("Width", 50),
    },
};
pub const dx_env = Module.Descriptor{
    .name = "Digitalis X Arc",
    .what = "RC contour",
    .words = "digisound british diy curtis cem3340 cem3320 modular dx_env",
    .in = &.{ v.cv("Gate"), v.cv("Trig") },
    .out = &.{ v.cv("Env"), v.cv("Inv"), v.cv("End") },
    .params = &.{
        v.curved("Attack", 1, 5000, 14),
        v.curved("Decay", 1, 6000, 380),
        v.knob("Sustain", 61),
        v.curved("Release", 1, 6000, 290),
    },
};
pub const dx_sum = Module.Descriptor{
    .name = "Digitalis X Alloy",
    .what = "Oscillator bus",
    .words = "digisound british diy curtis cem3340 cem3320 modular dx_sum",
    .in = &.{ v.audio("A"), v.audio("B"), v.audio("C"), v.cv("Balance") },
    .out = &.{ v.audio("Out"), v.audio("Ring") },
    .params = &.{
        v.knob("A", 52),
        v.knob("B", 37),
        v.knob("C", 15),
        v.knob("Ring", 12),
    },
};
pub const dx_vcf = Module.Descriptor{
    .name = "Digitalis X Iris",
    .what = "Four cells",
    .words = "digisound british diy curtis cem3340 cem3320 modular dx_vcf",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Key"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("First"), v.audio("Two"), v.audio("Three"), v.audio("Four") },
    .params = &.{
        v.curved("Cutoff", 25, 18000, 740),
        v.knob("Reso", 55),
        v.knob("Drive", 38),
        v.choice("Tap", &.{ "6dB", "12dB", "18dB", "24dB" }, 3),
        v.range("Depth", -100, 100, 68),
        v.knob("Track", 37),
    },
};
pub const dx_vca = Module.Descriptor{
    .name = "Digitalis X Product",
    .what = "Dual control",
    .words = "digisound british diy curtis cem3340 cem3320 modular dx_vca",
    .in = &.{ v.audio("In"), v.cv("Lin"), v.cv("Touch"), v.cv("Velo"), v.cv("Exp") },
    .out = &.{v.audio("Out")},
    .params = &.{
        v.knob("Bias", 0),
        v.range("Depth", -100, 100, 25),
        v.knob("Drive", 36),
        v.knob("Level", 68),
    },
};
