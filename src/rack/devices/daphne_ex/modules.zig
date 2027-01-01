const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
pub const de_motor = Module.Descriptor{
    .name = "Daphne EX Capstan",
    .what = "Film transport",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_motor",
    .in = &.{ v.cv("Reset"), v.cv("Speed"), v.cv("Hold") },
    .out = &.{ v.cv("Phase"), v.cv("Clock"), v.cv("Sine"), v.cv("Cycle") },
    .params = &.{
        v.curved("Rate", 1, 800, 31),
        v.curved("Glide", 1, 1000, 125),
        v.knob("Wow", 16),
        v.curved("Div", 1, 16, 8),
        v.range("Offset", 0, 359, 0),
        v.choice("Play", &.{ "Fwd", "Back", "Swing" }, 0),
    },
};
pub const de_film = Module.Descriptor{
    .name = "Daphne EX Ink",
    .what = "Optical score",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_film",
    .in = &.{ v.cv("Phase"), v.cv("Light"), v.cv("Lag") },
    .out = &.{ v.cv("Light"), v.cv("Pitch"), v.cv("Shape"), v.cv("Gate"), v.cv("Edge") },
    .params = &.{
        v.knob("A", 46),
        v.knob("B", 78),
        v.knob("C", 32),
        v.knob("D", 93),
        v.knob("E", 47),
        v.knob("F", 56),
        v.knob("G", 18),
        v.knob("H", 69),
    },
};
pub const de_relay = Module.Descriptor{
    .name = "Daphne EX Relay",
    .what = "Decision chain",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_relay",
    .in = &.{ v.cv("Clock"), v.cv("Reset"), v.cv("Chance") },
    .out = &.{ v.cv("Step"), v.cv("Gate"), v.cv("Hit") },
    .params = &.{
        v.knob("Odds", 72),
        v.range("Range", 0, 24, 7),
        v.curved("Delay", 1, 50, 8),
        v.knob("Bounce", 36),
    },
};
pub const de_pad = Module.Descriptor{
    .name = "Daphne EX Contact",
    .what = "Struck circuit",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_pad",
    .in = &.{ v.cv("Gate"), v.cv("Hit"), v.cv("Force") },
    .out = &.{ v.audio("Out"), v.cv("Env"), v.cv("Click") },
    .params = &.{
        v.curved("Tune", 35, 1800, 135),
        v.curved("Fall", 10, 2000, 180),
        v.knob("Bend", 49),
        v.knob("Noise", 39),
    },
};
pub const de_bank = Module.Descriptor{
    .name = "Daphne EX Beacon",
    .what = "Keyed test bank",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_bank",
    .in = &.{ v.cv("Pitch"), v.cv("Gate"), v.cv("Shape"), v.cv("Step"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("One"), v.audio("Two"), v.audio("Three"), v.audio("Four") },
    .params = &.{
        v.range("Tune", -36, 36, 0),
        v.knob("Spread", 17),
        v.knob("Warp", 29),
        v.knob("Bounce", 22),
        v.knob("Root", 95),
        v.knob("Pair", 38),
        v.knob("Third", 24),
        v.knob("Air", 17),
    },
};
pub const de_life = Module.Descriptor{
    .name = "Daphne EX Colony",
    .what = "Four tubes",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_life",
    .in = &.{ v.cv("Pitch"), v.cv("Gate"), v.cv("Heat"), v.audio("Seed") },
    .out = &.{ v.audio("Out"), v.audio("A"), v.audio("B"), v.audio("C"), v.audio("D") },
    .params = &.{
        v.range("Tune", -36, 36, -12),
        v.knob("Link", 42),
        v.knob("Drive", 45),
        v.knob("Stress", 29),
        v.curved("Cool", 50, 5000, 950),
        v.knob("Scatter", 32),
    },
};
pub const de_bus = Module.Descriptor{
    .name = "Daphne EX Exchange",
    .what = "Switch matrix",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_bus",
    .in = &.{ v.audio("A"), v.audio("B"), v.audio("C"), v.cv("Select"), v.cv("Fade") },
    .out = &.{ v.audio("Out"), v.audio("Left"), v.audio("Right") },
    .params = &.{
        v.knob("A", 81),
        v.knob("B", 33),
        v.knob("C", 18),
        v.choice("Route", &.{ "Sum", "Swap", "Chop" }, 0),
    },
};
pub const de_key = Module.Descriptor{
    .name = "Daphne EX Shutter",
    .what = "Optical keyer",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_key",
    .in = &.{ v.audio("In"), v.cv("Gate"), v.cv("Touch"), v.cv("Velo"), v.cv("Light") },
    .out = &.{ v.audio("Out"), v.cv("Env") },
    .params = &.{
        v.curved("Attack", 1, 3000, 29),
        v.curved("Release", 1, 5000, 365),
        v.knob("Bias", 0),
        v.knob("Depth", 53),
        v.knob("Tone", 65),
        v.knob("Drive", 43),
        v.choice("Mode", &.{ "Tube", "Cell", "Both" }, 2),
        v.knob("Sag", 21),
    },
};
pub const de_spring = Module.Descriptor{
    .name = "Daphne EX Coil",
    .what = "Spring tank",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_spring",
    .in = &.{ v.audio("In"), v.cv("Kick"), v.cv("Decay") },
    .out = &.{ v.audio("Out"), v.audio("Tank") },
    .params = &.{
        v.knob("Decay", 52),
        v.knob("Spread", 54),
        v.knob("Damp", 46),
        v.knob("Wet", 21),
    },
};
pub const de_tape = Module.Descriptor{
    .name = "Daphne EX Splice",
    .what = "Four heads",
    .words = "daphne oram optical tape radiophonic pioneers modular modular de_tape",
    .in = &.{ v.audio("In"), v.cv("Brake"), v.cv("Speed"), v.cv("Return") },
    .out = &.{ v.audio("Out"), v.audio("HeadA"), v.audio("HeadB"), v.audio("HeadC"), v.audio("HeadD") },
    .params = &.{
        v.curved("Time", 25, 600, 234),
        v.curved("Speed", 25, 175, 100),
        v.choice("Motor", &.{ "Run", "Stop" }, 0),
        v.curved("Coast", 10, 3000, 415),
        v.choice("Heads", &.{ "Fwd", "Split", "Back" }, 1),
        v.knob("Splice", 35),
        v.knob("Return", 24),
        v.knob("Wet", 28),
    },
};
