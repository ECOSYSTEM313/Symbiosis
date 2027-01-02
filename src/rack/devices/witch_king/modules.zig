const Module = @import("../../module.zig");
const v = @import("../../vintage.zig");
const parts = @import("analog").parts;
const tags = "witch king mono bass synth acid analog lead";
pub const dl_source = Module.Descriptor{
    .name = "Witch King Source",
    .what = "Dual core",
    .words = tags ++ " oscillator triangle sub",
    .in = &.{ v.cv("Pitch"), v.cv("PWM") },
    .out = &.{ v.audio("Mix"), v.audio("Saw"), v.audio("Pulse"), v.audio("Sub"), v.audio("Tri") },
    .params = &.{
        v.choice("Core", &.{ "Acid", "3340" }, 0), v.range("Tune", -24, 24, -12), v.knob("Width", 48), v.knob("PWM", 35),
        v.knob("Saw", 83),                         v.knob("Pulse", 20),           v.knob("Tri", 0),    v.knob("Sub", 22),
    },
};
pub const dl_env = Module.Descriptor{
    .name = "Witch King Strike",
    .what = "Accent + ADSR",
    .words = tags ++ " envelope velocity",
    .in = &.{ v.cv("Gate"), v.cv("Velo"), v.cv("Touch"), v.cv("Hit") },
    .out = &.{ v.cv("Sweep"), v.cv("Amp"), v.cv("Accent"), v.cv("ADSR") },
    .params = &.{
        v.choice("Sweep", &.{ "Acid", "ADSR" }, 0), v.range("Thresh", 1, 127, 100),   v.knob("Accent", 71),  v.knob("Touch", 54),
        v.curved("Attack", 1, 1500, 3),             v.curved("Decay", 20, 3000, 260), v.knob("Sustain", 86), v.curved("Release", 4, 3000, 76),
    },
};
pub const dl_filter = Module.Descriptor{
    .name = "Witch King Forge",
    .what = "VCF + VCA",
    .words = tags ++ " diode transistor ota filter",
    .in = &.{ v.audio("In"), v.cv("Env"), v.cv("Amp"), v.cv("Accent"), v.cv("Mod") },
    .out = &.{ v.audio("Out"), v.audio("VCF"), v.cv("Charge") },
    .params = &.{
        v.choice("Filter", &.{ "Diode", "Ladder", "OTA", "3320" }, 0), v.curved("Cutoff", 22, 15000, 186),                               v.knob("Res", 73),                              v.range("Env", -60, 70, 35),
        v.knob("Drive", 35),                                           v.range("C18 nF", 10, 68, @intFromFloat(parts.diode_caps_nf[0])), v.curved("C36 nF", 100, 3300, parts.accent_nf), v.knob("Level", 72),
    },
};
