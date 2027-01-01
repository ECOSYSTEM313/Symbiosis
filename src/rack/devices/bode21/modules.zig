const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const b21_bank = Module.Descriptor{
    .name = "BODE 21 Prism",
    .what = "16 fixed bands",
    .words = "bode electronotes diy modular b21_bank",
    .in = &.{ v.audio("In"), v.cv("Tilt") },
    .out = &.{ v.audio("Out"), v.audio("Bass"), v.audio("Body"), v.audio("Edge"), v.audio("Air") },
    .params = &.{
        v.range("Q", 1, 16, 4),
        v.range("Tilt", -100, 100, 0),
        v.knob("Bass", 72),
        v.knob("Body", 81),
        v.knob("Edge", 74),
        v.knob("Air", 58),
        v.knob("Wet", 65),
        v.knob("Level", 70),
        v.knob("80", 65),
        v.knob("115", 42),
        v.knob("165", 72),
        v.knob("235", 60),
        v.knob("335", 36),
        v.knob("475", 96),
        v.knob("675", 51),
        v.knob("960", 44),
        v.knob("1360", 79),
        v.knob("1930", 38),
        v.knob("2740", 92),
        v.knob("3890", 43),
        v.knob("5520", 75),
        v.knob("7400", 51),
        v.knob("9100", 63),
        v.knob("10500", 37),
    },
};
pub const b21_voc = Module.Descriptor{
    .name = "BODE 21 Voiceprint",
    .what = "16-band vocoder",
    .words = "bode electronotes diy modular b21_voc",
    .in = &.{ v.audio("Mod"), v.audio("Carrier"), v.cv("Shift"), v.cv("Hold") },
    .out = &.{ v.audio("Out"), v.audio("Wet"), v.cv("Peak") },
    .params = &.{
        v.range("Q", 1, 16, 4),
        v.curved("Attack", 1, 300, 4),
        v.curved("Release", 2, 1500, 96),
        v.range("Shift", -15, 15, 0),
        v.knob("Drive", 70),
        v.knob("Gate", 0),
        v.knob("Wet", 82),
        v.choice("Freeze", &.{ "Off", "On" }, 0),
        v.range("From1", 0, 16, 1),
        v.range("From2", 0, 16, 2),
        v.range("From3", 0, 16, 3),
        v.range("From4", 0, 16, 4),
        v.range("From5", 0, 16, 5),
        v.range("From6", 0, 16, 6),
        v.range("From7", 0, 16, 7),
        v.range("From8", 0, 16, 8),
        v.range("From9", 0, 16, 9),
        v.range("From10", 0, 16, 10),
        v.range("From11", 0, 16, 11),
        v.range("From12", 0, 16, 12),
        v.range("From13", 0, 16, 13),
        v.range("From14", 0, 16, 14),
        v.range("From15", 0, 16, 15),
        v.range("From16", 0, 16, 16),
    },
};
pub const b21_caps = Module.Descriptor{
    .name = "BODE 21 Carousel",
    .what = "Bi-N-Tic",
    .words = "bode electronotes diy modular b21_caps",
    .in = &.{ v.audio("In"), v.cv("Sync"), v.cv("Pitch"), v.cv("Sweep") },
    .out = &.{ v.audio("Out"), v.audio("Raw"), v.cv("Cycle"), v.cv("Div") },
    .params = &.{
        v.curved("Clock", 30, 16000, 1440),
        v.knob("Charge", 56),
        v.range("Return", -90, 90, 39),
        v.knob("Excite", 12),
        v.range("Depth", -100, 100, 31),
        v.knob("Track", 78),
        v.knob("Wet", 58),
        v.knob("Drive", 39),
    },
};
pub const b21_asr = Module.Descriptor{
    .name = "BODE 21 Canon",
    .what = "Analog register",
    .words = "bode electronotes diy modular b21_asr",
    .in = &.{ v.cv("In"), v.cv("Clock"), v.cv("Reset") },
    .out = &.{ v.cv("A"), v.cv("B"), v.cv("C"), v.cv("D") },
    .params = &.{
        v.curved("LeakA", 50, 60000, 22000),
        v.curved("LeakB", 50, 60000, 15400),
        v.curved("LeakC", 50, 60000, 11000),
        v.curved("LeakD", 50, 60000, 7200),
    },
};
pub const b21_phase = Module.Descriptor{
    .name = "BODE 21 Spiral",
    .what = "Barberpole",
    .words = "bode electronotes diy modular b21_phase",
    .in = &.{ v.audio("In"), v.cv("Rate") },
    .out = &.{ v.audio("Out"), v.audio("Sweep") },
    .params = &.{
        v.curved("Rate", 1, 400, 17),
        v.choice("Direction", &.{ "Up", "Down" }, 0),
        v.range("Return", -85, 85, 31),
        v.knob("Wet", 54),
    },
};
pub const b21_shift = Module.Descriptor{
    .name = "BODE 21 Dome",
    .what = "Sideband shift",
    .words = "bode electronotes diy modular b21_shift",
    .in = &.{ v.audio("In"), v.cv("FM") },
    .out = &.{ v.audio("Out"), v.audio("Up"), v.audio("Down"), v.audio("I"), v.audio("Q") },
    .params = &.{
        v.range("Hz", -1200, 1200, 7),
        v.range("Fine", -99, 99, 32),
        v.knob("FM", 17),
        v.knob("Wet", 41),
    },
};
pub const b21_osc = Module.Descriptor{
    .name = "BODE 21 Vector",
    .what = "Dual VCO",
    .words = "bode electronotes diy modular b21_osc",
    .in = &.{ v.cv("Pitch"), v.cv("Offset"), v.cv("PWM"), v.cv("Sync"), v.audio("FM") },
    .out = &.{ v.audio("Out"), v.audio("Saw"), v.audio("Pulse"), v.audio("Tri"), v.cv("Cycle") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.range("Fine", -100, 100, 0),
        v.range("Semi", -24, 36, 12),
        v.range("Detune", -100, 100, 5),
        v.knob("Width", 47),
        v.knob("Index", 19),
        v.choice("Sync", &.{ "Free", "Soft", "Hard" }, 1),
        v.knob("Balance", 35),
    },
};
pub const b21_shape = Module.Descriptor{
    .name = "BODE 21 Knee",
    .what = "Breakpoint",
    .words = "bode electronotes diy modular b21_shape",
    .in = &.{ v.audio("In"), v.cv("Shape") },
    .out = &.{ v.audio("Out"), v.audio("Fold") },
    .params = &.{
        v.range("Knee", 1, 99, 38),
        v.range("Height", -100, 100, 85),
        v.knob("Folds", 33),
        v.knob("Wet", 60),
    },
};
pub const b21_clip = Module.Descriptor{
    .name = "BODE 21 Glass",
    .what = "Diode pair",
    .words = "bode electronotes diy modular b21_clip",
    .in = &.{ v.audio("In"), v.cv("Drive") },
    .out = &.{ v.audio("Out"), v.audio("Diode") },
    .params = &.{
        v.knob("Drive", 48),
        v.range("Bias", -100, 100, 8),
        v.choice("Pair", &.{ "Soft", "Hard", "Odd" }, 0),
        v.knob("Wet", 38),
    },
};
pub const b21_ladder = Module.Descriptor{
    .name = "BODE 21 Flux",
    .what = "Four-pole",
    .words = "bode electronotes diy modular b21_ladder",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Key"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("Low"), v.audio("Band"), v.audio("High") },
    .params = &.{
        v.curved("Cutoff", 30, 18000, 850),
        v.knob("Reso", 47),
        v.knob("Drive", 33),
        v.choice("Mode", &.{ "LP4", "LP2", "BP", "HP" }, 0),
        v.range("Depth", -100, 100, 51),
        v.knob("Track", 44),
        v.choice("Loop", &.{ "Clean", "Fold", "Diode" }, 1),
        v.knob("Morph", 15),
    },
};
pub const b21_gain = Module.Descriptor{
    .name = "BODE 21 Bridge",
    .what = "Ring and VCA",
    .words = "bode electronotes diy modular b21_gain",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Touch"), v.cv("Velo"), v.audio("Y") },
    .out = &.{ v.audio("Out"), v.audio("Ring") },
    .params = &.{
        v.knob("Bias", 0),
        v.knob("Drive", 42),
        v.knob("Ring", 17),
        v.knob("Level", 70),
    },
};
pub const b21_env = Module.Descriptor{
    .name = "BODE 21 Orbit",
    .what = "Resonant ADSR",
    .words = "bode electronotes diy modular b21_env",
    .in = &.{ v.cv("Gate"), v.cv("Trig") },
    .out = &.{ v.cv("Env"), v.cv("Ring"), v.cv("Inv"), v.cv("End") },
    .params = &.{
        v.curved("Attack", 1, 5000, 9),
        v.curved("Decay", 2, 5000, 347),
        v.knob("Sustain", 61),
        v.curved("Release", 2, 6000, 280),
        v.curved("Rate", 1, 160, 21),
        v.knob("Damping", 33),
        v.knob("Depth", 45),
        v.choice("Cycle", &.{ "Off", "On" }, 0),
    },
};
pub const b21_svf = Module.Descriptor{
    .name = "BODE 21 Axis",
    .what = "State variable",
    .words = "bode electronotes diy modular b21_svf",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Key"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("Low"), v.audio("Band"), v.audio("High"), v.audio("Notch") },
    .params = &.{
        v.curved("Cutoff", 30, 18000, 730),
        v.knob("Q", 60),
        v.choice("Mode", &.{ "LP", "BP", "HP", "Notch" }, 0),
        v.knob("Drive", 42),
        v.range("Depth", -100, 100, 57),
        v.knob("Track", 49),
    },
};
pub const b21_noise = Module.Descriptor{
    .name = "BODE 21 Grain",
    .what = "PRBS",
    .words = "bode electronotes diy modular b21_noise",
    .in = &.{ v.cv("Clock"), v.cv("Reset") },
    .out = &.{ v.audio("Noise"), v.cv("Bit"), v.cv("Clock"), v.cv("Stepped") },
    .params = &.{
        v.curved("Rate", 1, 20000, 7700),
        v.choice("Length", &.{ "7bit", "15bit", "23bit" }, 2),
        v.knob("Color", 58),
        v.knob("Level", 80),
    },
};
pub const b21_hold = Module.Descriptor{
    .name = "BODE 21 Latch",
    .what = "FET storage",
    .words = "bode electronotes diy modular b21_hold",
    .in = &.{ v.cv("In"), v.cv("Clock"), v.cv("Track") },
    .out = &.{ v.cv("Out"), v.cv("Raw"), v.cv("Delta") },
    .params = &.{
        v.curved("Leak", 50, 60000, 12300),
        v.curved("Slew", 1, 4000, 59),
        v.choice("Lag", &.{ "Pre", "Post" }, 1),
        v.knob("Span", 48),
    },
};
pub const b21_pll = Module.Descriptor{
    .name = "BODE 21 Lock",
    .what = "Sample PLL",
    .words = "bode electronotes diy modular b21_pll",
    .in = &.{ v.cv("Ref"), v.cv("Pitch") },
    .out = &.{ v.audio("Tone"), v.cv("Phase"), v.cv("Clock"), v.cv("Error") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.knob("Range", 70),
        v.knob("Pull", 41),
        v.curved("Lag", 1, 1200, 48),
    },
};
pub const b21_walk = Module.Descriptor{
    .name = "BODE 21 Murmur",
    .what = "Slow chaos",
    .words = "bode electronotes diy modular b21_walk",
    .in = &.{ v.cv("Rate"), v.cv("Reset") },
    .out = &.{ v.cv("X"), v.cv("Y"), v.cv("Z"), v.cv("Plus"), v.cv("Minus") },
    .params = &.{
        v.curved("Rate", 1, 300, 45),
        v.knob("Span", 66),
        v.range("Bend", 30, 150, 86),
        v.range("Bias", -100, 100, 0),
    },
};
pub const b21_rect = Module.Descriptor{
    .name = "BODE 21 Divide",
    .what = "Difference CV",
    .words = "bode electronotes diy modular b21_rect",
    .in = &.{ v.cv("A"), v.cv("B"), v.cv("C"), v.cv("D") },
    .out = &.{ v.cv("Plus"), v.cv("Minus"), v.cv("Diff"), v.cv("Gate") },
    .params = &.{
        v.knob("A", 80),
        v.knob("B", 40),
        v.knob("C", 73),
        v.knob("D", 57),
    },
};
pub const b21_clock = Module.Descriptor{
    .name = "BODE 21 Pulse",
    .what = "Clock tree",
    .words = "bode electronotes diy modular b21_clock",
    .in = &.{ v.cv("Reset"), v.cv("Rate") },
    .out = &.{ v.cv("Beat"), v.cv("Half"), v.cv("Third"), v.cv("Quad") },
    .params = &.{
        v.curved("Rate", 1, 400, 42),
        v.knob("Width", 44),
        v.knob("Swing", 18),
        v.choice("Run", &.{ "Stop", "Run" }, 1),
    },
};
pub const b21_seq = Module.Descriptor{
    .name = "BODE 21 Steps",
    .what = "Eight voltages",
    .words = "bode electronotes diy modular b21_seq",
    .in = &.{ v.cv("Clock"), v.cv("Reset") },
    .out = &.{ v.cv("Out"), v.cv("Gate"), v.cv("End") },
    .params = &.{
        v.range("A", -24, 24, 0),
        v.range("B", -24, 24, 0),
        v.range("C", -24, 24, 0),
        v.range("D", -24, 24, 0),
        v.range("E", -24, 24, 0),
        v.range("F", -24, 24, 0),
        v.range("G", -24, 24, 0),
        v.range("H", -24, 24, 0),
    },
};
pub const b21_quant = Module.Descriptor{
    .name = "BODE 21 Grid",
    .what = "Scale CV",
    .words = "bode electronotes diy modular b21_quant",
    .in = &.{ v.cv("In"), v.cv("Trans") },
    .out = &.{ v.cv("Out"), v.cv("Change") },
    .params = &.{
        v.choice("Scale", &.{ "Chrom", "Major", "Minor", "Fifth" }, 2),
        v.range("Root", 0, 11, 0),
        v.knob("Span", 75),
        v.range("Glide", 0, 500, 32),
    },
};

pub const b21_cells = Module.Descriptor{
    .name = "BODE 21 Colony",
    .what = "16 cells",
    .words = "bode cellular automata chaos gates trigger cv",
    .in = &.{ v.cv("Clock"), v.cv("Reset"), v.cv("Inject"), v.cv("Hold") },
    .out = &.{ v.cv("A"), v.cv("B"), v.cv("CV"), v.cv("Density"), v.cv("Change") },
    .params = &.{
        v.choice("Rule", &.{ "90", "150", "Split" }, 2), v.range("Seed", 1, 65535, 93), v.choice("Edge", &.{ "Open", "Wrap" }, 0), v.range("Tap A", 1, 16, 1),
        v.range("Tap B", 1, 16, 6),                      v.range("Span", 0, 36, 12),    v.range("Slew", 0, 500, 0),                v.range("Loop", 0, 64, 0),
    },
};
const routes = &.{ "Off", "A", "B", "AB", "C", "AC", "BC", "ABC", "D", "AD", "BD", "ABD", "CD", "ACD", "BCD", "ABCD" };
pub const b21_matrix = Module.Descriptor{
    .name = "BODE 21 Crossbar",
    .what = "4 x 4 switch",
    .words = "bode matrix routing switch mixer",
    .in = &.{ v.audio("A"), v.audio("B"), v.audio("C"), v.audio("D") },
    .out = &.{ v.audio("1"), v.audio("2"), v.audio("3"), v.audio("4") },
    .params = &.{
        v.choice("Row 1", routes, 1), v.choice("Row 2", routes, 2), v.choice("Row 3", routes, 4), v.choice("Row 4", routes, 8),
        v.knob("Gain 1", 100),        v.knob("Gain 2", 100),        v.knob("Gain 3", 100),        v.knob("Gain 4", 100),
    },
};
