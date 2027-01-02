const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const sc_osc = Module.Descriptor{
    .name = "Scorpio 900 Helix",
    .what = "Triangle shaper",
    .words = "scorpio 900 diy ota sample hold modular sc_osc",
    .in = &.{ v.cv("Pitch"), v.cv("PWM"), v.cv("FM") },
    .out = &.{ v.audio("Sine"), v.audio("Tri"), v.audio("Saw"), v.audio("Pulse"), v.cv("Cycle") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.range("Fine", -100, 100, 0),
        v.knob("Width", 50),
        v.knob("PWM", 32),
        v.knob("Purity", 57),
        v.range("Sym", -100, 100, 0),
        v.knob("FM", 13),
        v.knob("Drift", 17),
    },
};
pub const sc_lfo = Module.Descriptor{
    .name = "Scorpio 900 Tides",
    .what = "Split cores",
    .words = "scorpio 900 diy ota sample hold modular sc_lfo",
    .in = &.{ v.cv("Reset"), v.cv("Rate") },
    .out = &.{ v.cv("Tri"), v.cv("Pulse"), v.cv("Saw"), v.cv("Clock") },
    .params = &.{
        v.curved("RateA", 1, 400, 12),
        v.curved("RateB", 1, 400, 53),
        v.knob("Width", 49),
        v.knob("Depth", 74),
    },
};
pub const sc_hold = Module.Descriptor{
    .name = "Scorpio 900 Amber",
    .what = "Sample and hold",
    .words = "scorpio 900 diy ota sample hold modular sc_hold",
    .in = &.{ v.cv("In"), v.cv("Clock") },
    .out = &.{ v.cv("Hold"), v.cv("Random"), v.audio("White"), v.audio("Pink") },
    .params = &.{
        v.curved("Leak", 50, 60000, 4200),
        v.curved("Slew", 1, 500, 6),
        v.knob("Span", 36),
        v.choice("Source", &.{ "White", "Pink", "Rect" }, 1),
    },
};
pub const sc_env = Module.Descriptor{
    .name = "Scorpio 900 Bow",
    .what = "RC contour",
    .words = "scorpio 900 diy ota sample hold modular sc_env",
    .in = &.{ v.cv("Gate"), v.cv("Trig") },
    .out = &.{ v.cv("Env"), v.cv("Inv"), v.cv("End") },
    .params = &.{
        v.curved("Attack", 1, 5000, 25),
        v.curved("Decay", 1, 6000, 450),
        v.knob("Sustain", 69),
        v.curved("Release", 1, 6000, 550),
    },
};
pub const sc_ring = Module.Descriptor{
    .name = "Scorpio 900 Cross",
    .what = "Four quadrants",
    .words = "scorpio 900 diy ota sample hold modular sc_ring",
    .in = &.{ v.audio("X"), v.audio("Y"), v.audio("Noise"), v.cv("Mix") },
    .out = &.{ v.audio("Out"), v.audio("XY") },
    .params = &.{
        v.knob("X", 46),
        v.knob("Y", 17),
        v.knob("Product", 54),
        v.knob("Noise", 3),
    },
};
pub const sc_vcf = Module.Descriptor{
    .name = "Scorpio 900 Ember",
    .what = "Buffered OTA",
    .words = "scorpio 900 diy ota sample hold modular sc_vcf",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Key"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("Band"), v.audio("High") },
    .params = &.{
        v.curved("Cutoff", 25, 18000, 920),
        v.knob("Reso", 47),
        v.knob("Drive", 39),
        v.knob("Buffer", 72),
        v.range("Depth", -100, 100, 47),
        v.knob("Track", 40),
    },
};
pub const sc_multi = Module.Descriptor{
    .name = "Scorpio 900 Compass",
    .what = "State variable",
    .words = "scorpio 900 diy ota sample hold modular sc_multi",
    .in = &.{ v.audio("In"), v.cv("Sweep"), v.cv("Q"), v.cv("Key") },
    .out = &.{ v.audio("Out"), v.audio("Low"), v.audio("Band"), v.audio("High"), v.audio("Notch") },
    .params = &.{
        v.curved("Cutoff", 25, 18000, 1460),
        v.knob("Reso", 54),
        v.choice("Mode", &.{ "LP", "BP", "HP", "Notch" }, 3),
        v.knob("Wet", 46),
        v.range("Depth", -100, 100, 64),
        v.knob("Track", 0),
    },
};
pub const sc_vca = Module.Descriptor{
    .name = "Scorpio 900 Twin",
    .what = "Parallel OTAs",
    .words = "scorpio 900 diy ota sample hold modular sc_vca",
    .in = &.{ v.audio("In"), v.cv("Lin"), v.cv("Touch"), v.cv("Velo"), v.cv("Exp") },
    .out = &.{ v.audio("Out"), v.audio("Lin"), v.audio("Exp") },
    .params = &.{
        v.knob("Bias", 0),
        v.knob("Linear", 62),
        v.knob("Expo", 48),
        v.knob("Level", 74),
    },
};
