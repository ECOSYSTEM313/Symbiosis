//! Three instruments around the circuits that went their own ways: amplifiers
//! without capacitors, logic chips, and tubes with gas in them.
const Voice = @import("voice.zig");
const Part = Voice.Part;
const build = Voice.build;

// Two raw oscillators beat against each other in front of the bare amplifiers.
// The slow wave is there from the start, the wheel pushes the filter towards its
// howl, and pressure opens it.
pub const vostok = Voice.About{
    .name = "Vostok",
    .what = "Howling duo lead",
    .words = "polivoks formanta soviet russian ussr kr140ud12 vintage analog bass lead raw scream howl mono duo",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "LEGATO", 1 }, .{ "GLIDE MS", 38 } } },
        .wobble = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 45 } } },
        .one = Part{ .kind = .ms_vco, .set = &.{ .{ "SAW", 75 }, .{ "PULSE", 25 }, .{ "CURVE", 28 }, .{ "AGE", 55 } } },
        .two = Part{ .kind = .ms_vco, .set = &.{ .{ "OCTAVE", -1 }, .{ "FINE", 7 }, .{ "SAW", 20 }, .{ "PULSE", 70 }, .{ "WIDTH", 42 }, .{ "PWM AMT", 35 }, .{ "AGE", 60 } } },
        .bite = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 380 }, .{ "SUSTAIN", 28 }, .{ "RELEASE", 180 }, .{ "VELO", 55 } } },
        .hold = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 900 }, .{ "SUSTAIN", 78 }, .{ "RELEASE", 140 } } },
        .filter = Part{ .kind = .bare_vcf, .under = true, .set = &.{ .{ "CUTOFF", 330 }, .{ "RESO", 66 }, .{ "CV AMT", 46 }, .{ "KEY", 45 }, .{ "DRIVE DB", 6 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 48 }, .{ "VELO", 45 } } },
    }, .{
        .{ .voices, "Pitch", .one, "Pitch" },
        .{ .voices, "Pitch", .two, "Pitch" },
        .{ .voices, "Pitch", .filter, "Pitch" },
        .{ .voices, "Gate", .bite, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .bite, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .filter, "Reso" },
        .{ .voices, "Press", .filter, "Cutoff" },
        .{ .wobble, "Out", .two, "PWM" },
        .{ .one, "Out", .filter, "In" },
        .{ .two, "Out", .filter, "In" },
        .{ .bite, "Env", .filter, "Cutoff" },
        .{ .filter, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};

// Clocked oscillators, as they were in the first cheap synthesizers with digital
// pitch, into a filter of logic chips that is driven into its ends. The wheel
// moves the pulse, and velocity makes it dirtier.
pub const mimas = Voice.About{
    .name = "Mimas",
    .what = "Dirty logic bass",
    .words = "edp wasp cd4069 cmos inverter vintage british digital clocked oscillator filter bass gnat mono dirty",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "KEEP", 1 } } },
        .one = Part{ .kind = .juno_dco, .set = &.{ .{ "RANGE", 0 }, .{ "SAW", 65 }, .{ "PULSE", 45 }, .{ "SUB", 0 }, .{ "WIDTH", 50 }, .{ "PWM AMT", 70 } } },
        .two = Part{ .kind = .juno_dco, .set = &.{ .{ "RANGE", 1 }, .{ "FINE", 6 }, .{ "SAW", 0 }, .{ "PULSE", 55 }, .{ "SUB", 25 }, .{ "WIDTH", 32 }, .{ "PWM AMT", -45 } } },
        .bite = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 260 }, .{ "SUSTAIN", 18 }, .{ "RELEASE", 120 }, .{ "VELO", 70 } } },
        .hold = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 700 }, .{ "SUSTAIN", 65 }, .{ "RELEASE", 90 } } },
        .filter = Part{ .kind = .logic_vcf, .under = true, .set = &.{ .{ "CUTOFF", 240 }, .{ "RESO", 74 }, .{ "CV AMT", 52 }, .{ "KEY", 40 }, .{ "DRIVE DB", 8 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 60 }, .{ "VELO", 40 } } },
    }, .{
        .{ .voices, "Pitch", .one, "Pitch" },
        .{ .voices, "Pitch", .two, "Pitch" },
        .{ .voices, "Pitch", .filter, "Pitch" },
        .{ .voices, "Gate", .bite, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .bite, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .one, "PWM" },
        .{ .voices, "Mod", .two, "PWM" },
        .{ .voices, "Press", .filter, "Cutoff" },
        .{ .one, "Out", .filter, "In" },
        .{ .two, "Out", .filter, "In" },
        .{ .bite, "Env", .filter, "Cutoff" },
        .{ .filter, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};

// The played tone, a fourth part and a fifth part of it below, and two filters
// side by side that stand still like the formants of a voice. The wheel loosens
// the lower tubes until they jump between divisions.
pub const umbriel = Voice.About{
    .name = "Umbriel",
    .what = "Undertone choir",
    .words = "trautonium trautwein sala thyratron neon subharmonic undertone formant vintage early electronic organ choir drone poly",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 4 }, .{ "GLIDE MS", 30 }, .{ "VIBRATO", 10 } } },
        .tubes = Part{ .kind = .gas_tubes, .set = &.{ .{ "OCTAVE", 1 }, .{ "MASTER", 34 }, .{ "DIVIDE 1", 4 }, .{ "LEVEL 1", 46 }, .{ "DIVIDE 2", 5 }, .{ "LEVEL 2", 38 }, .{ "CURVE", 45 }, .{ "HAZE", 14 } } },
        .hold = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 45 }, .{ "DECAY", 1400 }, .{ "SUSTAIN", 72 }, .{ "RELEASE", 480 }, .{ "VELO", 35 } } },
        .chest = Part{ .kind = .bridge_vcf, .under = true, .set = &.{ .{ "MODE", 0 }, .{ "CUTOFF", 520 }, .{ "RESO", 58 }, .{ "KEY", 10 }, .{ "CV AMT", 20 } } },
        .mouth = Part{ .kind = .bridge_vcf, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 1650 }, .{ "RESO", 66 }, .{ "KEY", 10 }, .{ "CV AMT", -18 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 26 }, .{ "VELO", 50 } } },
    }, .{
        .{ .voices, "Pitch", .tubes, "Pitch" },
        .{ .voices, "Pitch", .chest, "Pitch" },
        .{ .voices, "Pitch", .mouth, "Pitch" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .hold, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .tubes, "Lock" },
        .{ .voices, "Press", .chest, "Cutoff" },
        .{ .voices, "Press", .mouth, "Cutoff" },
        .{ .tubes, "Out", .chest, "In" },
        .{ .tubes, "Out", .mouth, "In" },
        .{ .hold, "Env", .chest, "Cutoff" },
        .{ .hold, "Env", .mouth, "Cutoff" },
        .{ .chest, "Out", .amp, "In" },
        .{ .mouth, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};
