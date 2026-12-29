//! Three instruments around a shared pitch and pulse-width controller.
const Voice = @import("voice.zig");
const Part = Voice.Part;
const build = Voice.build;

// Two ranks at concert pitch and one an octave below. The wheel moves
// the two pulses in opposite directions. Overlap notes to keep the
// contours open, then lean into a note for vibrato and a brighter ladder.
pub const pleiades = Voice.About{
    .name = "Pleiades",
    .what = "Three-rank brass",
    .words = "cabinets moog modular system 55 vintage analog 921a 921b 904a 911 brass mono lead glide legato pwm ladder",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "LEGATO", 1 }, .{ "GLIDE MS", 46 }, .{ "VIBRATO", 18 } } },
        .bank = Part{ .kind = .trident, .set = &.{ .{ "C TUNE", -12 }, .{ "DETUNE", 6 }, .{ "PWM AMT", 76 } } },
        .reed = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 0 }, .{ "SAW", 72 }, .{ "PULSE", 28 }, .{ "WIDTH", 34 }, .{ "PWM AMT", 68 }, .{ "AGE", 17 } } },
        .horn = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 0 }, .{ "SAW", 42 }, .{ "PULSE", 58 }, .{ "WIDTH", 46 }, .{ "PWM AMT", -77 }, .{ "AGE", 15 } } },
        .pedal = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 63 }, .{ "TRIANGLE", 24 }, .{ "SAW", 13 }, .{ "AGE", 8 } } },
        .flare = Part{ .kind = .moog911, .under = true, .set = &.{ .{ "ATTACK", 36 }, .{ "HOLD", 54 }, .{ "DECAY", 540 }, .{ "SUSTAIN", 34 }, .{ "RELEASE", 245 }, .{ "VELO", 65 } } },
        .hold = Part{ .kind = .moog911, .under = true, .set = &.{ .{ "ATTACK", 10 }, .{ "DECAY", 960 }, .{ "SUSTAIN", 86 }, .{ "RELEASE", 195 } } },
        .mix = Part{ .kind = .spillway, .under = true, .set = &.{ .{ "A", 68 }, .{ "B", 53 }, .{ "C", 47 }, .{ "DRIVE DB", 7 }, .{ "BIAS", 9 }, .{ "LEVEL", 78 } } },
        .ladder = Part{ .kind = .moog904, .under = true, .set = &.{ .{ "CUTOFF", 510 }, .{ "RESO", 32 }, .{ "CV AMT", 32 }, .{ "KEY", 64 }, .{ "DRIVE DB", 4 } } },
        .amp = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 52 }, .{ "B", 23 }, .{ "VELO", 42 } } },
    }, .{
        .{ .voices, "Pitch", .bank, "Pitch" },
        .{ .voices, "Pitch", .ladder, "Pitch" },
        .{ .voices, "Gate", .flare, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .flare, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .bank, "PWM" },
        .{ .voices, "Press", .ladder, "Cutoff" },
        .{ .bank, "A", .reed, "Pitch" },
        .{ .bank, "B", .horn, "Pitch" },
        .{ .bank, "C", .pedal, "Pitch" },
        .{ .bank, "Width", .reed, "PWM" },
        .{ .bank, "Width", .horn, "PWM" },
        .{ .reed, "Out", .mix, "A" },
        .{ .horn, "Out", .mix, "B" },
        .{ .pedal, "Out", .mix, "C" },
        .{ .mix, "Out", .ladder, "In" },
        .{ .flare, "Env", .ladder, "Cutoff" },
        .{ .ladder, "Out", .amp, "A" },
        .{ .hold, "Env", .amp, "Lin" },
        .{ .hold, "Env", .amp, "Exp" },
    }),
};

// Strike the octave against the fundamental through the linear FM input.
// Pressure sustains the octave modulation. The wheel introduces a second
// modulator at the third harmonic, independent of the hammer's decay.
pub const rigel = Voice.About{
    .name = "Rigel",
    .what = "Linear FM tines",
    .words = "cabinets moog modular 921 911 vintage analog linear fm poly keys electric piano tines hammer bell mallet",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{.{ "CARDS", 4 }} },
        .bank = Part{ .kind = .trident, .set = &.{ .{ "B TUNE", 12 }, .{ "C TUNE", 19 }, .{ "DETUNE", 0 } } },
        .octave = Part{ .kind = .moog921, .set = &.{ .{ "START AT", 25 }, .{ "AGE", 3 } } },
        .twelfth = Part{ .kind = .moog921, .set = &.{ .{ "FINE", 2 }, .{ "AGE", 2 } } },
        .tine = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 91 }, .{ "TRIANGLE", 9 }, .{ "LIN AMT", 89 }, .{ "AGE", 3 } } },
        .hammer = Part{ .kind = .moog911, .under = true, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 235 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 65 }, .{ "VELO", 91 }, .{ "KEY", 40 } } },
        .ring = Part{ .kind = .moog911, .under = true, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 2740 }, .{ "SUSTAIN", 7 }, .{ "RELEASE", 355 }, .{ "KEY", 30 } } },
        .depth = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 68 }, .{ "B", 77 } } },
        .amp = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 18 }, .{ "B", 4 }, .{ "VELO", 70 }, .{ "PAN AMT", 28 } } },
    }, .{
        .{ .voices, "Pitch", .bank, "Pitch" },
        .{ .voices, "Pitch", .hammer, "Pitch" },
        .{ .voices, "Pitch", .ring, "Pitch" },
        .{ .voices, "Gate", .hammer, "Gate" },
        .{ .voices, "Gate", .ring, "Gate" },
        .{ .voices, "Gate", .octave, "Start" },
        .{ .voices, "Gate", .twelfth, "Start" },
        .{ .voices, "Gate", .tine, "Start" },
        .{ .voices, "Velo", .hammer, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Spread", .amp, "Pan" },
        .{ .voices, "Press", .depth, "Lin" },
        .{ .voices, "Mod", .depth, "Exp" },
        .{ .bank, "A", .tine, "Pitch" },
        .{ .bank, "B", .octave, "Pitch" },
        .{ .bank, "C", .twelfth, "Pitch" },
        .{ .octave, "Out", .depth, "A" },
        .{ .twelfth, "Out", .depth, "B" },
        .{ .hammer, "Env", .depth, "Lin" },
        .{ .depth, "Out", .tine, "Lin FM" },
        .{ .tine, "Out", .amp, "A" },
        .{ .octave, "Out", .amp, "B" },
        .{ .ring, "Env", .amp, "Lin" },
        .{ .hammer, "Env", .amp, "Exp" },
    }),
};

// A moving gap between the two filters cuts through a pair of reeds.
// A held chord brings in a high flute above the gap on a separate VCA.
// The wheel narrows the gap and speeds the pulse movement.
pub const hyperion = Voice.About{
    .name = "Hyperion",
    .what = "Reeds and flute",
    .words = "cabinets moog modular 921 904c 911a vintage analog poly pad choir ensemble notch band reject pwm reeds flute swell",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{.{ "CARDS", 1 }} },
        .bank = Part{ .kind = .trident, .set = &.{ .{ "C TUNE", 19 }, .{ "DETUNE", 7 }, .{ "PWM AMT", 73 } } },
        .left = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 13 }, .{ "SAW", 19 }, .{ "PULSE", 42 }, .{ "WIDTH", 38 }, .{ "PWM AMT", 53 }, .{ "AGE", 22 } } },
        .right = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 0 }, .{ "SAW", 36 }, .{ "PULSE", 31 }, .{ "WIDTH", 42 }, .{ "PWM AMT", -64 }, .{ "AGE", 25 } } },
        .flute = Part{ .kind = .moog921, .set = &.{ .{ "SINE", 73 }, .{ "TRIANGLE", 19 }, .{ "AGE", 13 } } },
        .drift = Part{ .kind = .lfo, .under = true, .set = &.{ .{ "RATE HZ", 21 }, .{ "CV AMT", 41 }, .{ "AMOUNT", 87 } } },
        .swell = Part{ .kind = .moog911, .under = true, .set = &.{ .{ "ATTACK", 168 }, .{ "DECAY", 2150 }, .{ "SUSTAIN", 75 }, .{ "RELEASE", 1180 } } },
        .bloom = Part{ .kind = .moog911, .under = true, .set = &.{ .{ "DELAY", 280 }, .{ "ATTACK", 1120 }, .{ "DECAY", 2470 }, .{ "SUSTAIN", 52 }, .{ "RELEASE", 920 }, .{ "VELO", 64 } } },
        .gap = Part{ .kind = .moog904, .under = true, .set = &.{ .{ "MODE", 3 }, .{ "CUTOFF", 830 }, .{ "RESO", 22 }, .{ "KEY", 81 }, .{ "CV AMT", 19 }, .{ "WIDTH", 23 }, .{ "WIDTH CV", -26 } } },
        .amp = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 42 }, .{ "B", 15 }, .{ "VELO", 42 }, .{ "PAN AMT", 48 } } },
    }, .{
        .{ .voices, "Pitch", .bank, "Pitch" },
        .{ .voices, "Pitch", .gap, "Pitch" },
        .{ .voices, "Gate", .swell, "Gate" },
        .{ .voices, "Gate", .bloom, "Gate" },
        .{ .voices, "Velo", .bloom, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Spread", .amp, "Pan" },
        .{ .voices, "Mod", .drift, "Rate" },
        .{ .voices, "Mod", .gap, "Width" },
        .{ .voices, "Press", .gap, "Cutoff" },
        .{ .drift, "Out", .bank, "PWM" },
        .{ .bank, "A", .left, "Pitch" },
        .{ .bank, "B", .right, "Pitch" },
        .{ .bank, "C", .flute, "Pitch" },
        .{ .bank, "Width", .left, "PWM" },
        .{ .bank, "Width", .right, "PWM" },
        .{ .left, "Out", .gap, "In" },
        .{ .right, "Out", .gap, "In" },
        .{ .bloom, "Env", .gap, "Cutoff" },
        .{ .gap, "Out", .amp, "A" },
        .{ .flute, "Out", .amp, "B" },
        .{ .swell, "Env", .amp, "Lin" },
        .{ .bloom, "Env", .amp, "Exp" },
    }),
};
