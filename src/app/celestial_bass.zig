//! Three ways to play a single gliding voice with both hands.
const Voice = @import("voice.zig");
const Part = Voice.Part;
const build = Voice.build;

/// The wheel moves between the 303's two waveforms. A low Juno pulse takes
/// its own path around the diode ladder, keeping its weight at high resonance.
pub const io = Voice.About{
    .name = "Io",
    .what = "Two-layer acid bass",
    .words = "celestial vintage analog roland tb-303 juno ir3109 diode ladder acid slide sub pulse vector mono bass",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 62 }, .{ "LEGATO", 1 } } },
        .sub = Part{ .kind = .juno_dco, .set = &.{ .{ "RANGE", 0 }, .{ "SAW", 0 }, .{ "SUB", 0 }, .{ "PULSE", 8 }, .{ "WIDTH", 50 }, .{ "PWM AMT", -44 } } },
        .acid = Part{ .kind = .acid_vco, .set = &.{.{ "AGE", 16 }} },
        .bite = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 310 }, .{ "SUSTAIN", 5 }, .{ "RELEASE", 100 }, .{ "VELO", 76 } } },
        .hold = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 790 }, .{ "SUSTAIN", 65 }, .{ "RELEASE", 66 } } },
        .body = Part{ .kind = .ir3109, .under = true, .set = &.{ .{ "CUTOFF", 226 }, .{ "RESO", 12 }, .{ "KEY", 92 } } },
        .waves = Part{ .kind = .vector_mixer, .under = true, .set = &.{ .{ "X", -56 }, .{ "C", 80 } } },
        .ladder = Part{ .kind = .diode_ladder, .under = true, .set = &.{ .{ "CUTOFF", 293 }, .{ "RESO", 72 }, .{ "CV AMT", 45 }, .{ "KEY", 26 }, .{ "DRIVE DB", 5 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 150 }, .{ "VELO", 42 } } },
    }, .{
        .{ .voices, "Pitch", .sub, "Pitch" },
        .{ .voices, "Pitch", .acid, "Pitch" },
        .{ .voices, "Pitch", .body, "Pitch" },
        .{ .voices, "Pitch", .ladder, "Pitch" },
        .{ .voices, "Gate", .bite, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .bite, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .waves, "X" },
        .{ .voices, "Mod", .sub, "PWM" },
        .{ .voices, "Press", .ladder, "Cutoff" },
        .{ .sub, "Out", .body, "In" },
        .{ .acid, "Out", .waves, "A" },
        .{ .acid, "Square", .waves, "C" },
        .{ .waves, "Out", .ladder, "In" },
        .{ .bite, "Env", .ladder, "Cutoff" },
        .{ .body, "Out", .amp, "In" },
        .{ .ladder, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};

/// Two beating saws go through a transistor ladder. The 921 underneath
/// starts in phase with each attack. Its sine goes straight to the VCA,
/// while the wheel sends its triangle to the cutoff at audio rate.
pub const titan = Voice.About{
    .name = "Titan",
    .what = "Three-oscillator bass",
    .words = "celestial vintage analog moog model d minimoog taurus pedals 921 911 sub deep bass mono ladder filter fm",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 82 }, .{ "LEGATO", 1 }, .{ "KEEP", 1 } } },
        .a = Part{ .kind = .model_d, .set = &.{ .{ "FINE", -3 }, .{ "LEVEL", 72 }, .{ "AGE", 22 }, .{ "ROUND", 35 } } },
        .b = Part{ .kind = .model_d, .set = &.{ .{ "FINE", 5 }, .{ "LEVEL", 55 }, .{ "AGE", 19 } } },
        .sub = Part{ .kind = .vesta1_vco, .set = &.{ .{ "OCTAVE", -1 }, .{ "SINE", 48 }, .{ "AGE", 6 } } },
        .sweep = Part{ .kind = .vesta1_env, .under = true, .set = &.{ .{ "ATTACK", 17 }, .{ "HOLD", 62 }, .{ "DECAY", 710 }, .{ "SUSTAIN", 22 }, .{ "RELEASE", 320 }, .{ "VELO", 54 } } },
        .hold = Part{ .kind = .vesta1_env, .under = true, .set = &.{ .{ "ATTACK", 11 }, .{ "DECAY", 1060 }, .{ "SUSTAIN", 89 }, .{ "RELEASE", 280 } } },
        .wheel = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "OSC B", 38 }, .{ "FREQ", 0 }, .{ "FILTER", 100 } } },
        .ladder = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 184 }, .{ "RESO", 36 }, .{ "CV AMT", 37 }, .{ "KEY", 52 }, .{ "DRIVE DB", 9 }, .{ "BASS", 32 }, .{ "AGE", 25 } } },
        .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 18 }, .{ "VELO", 36 }, .{ "DRIVE DB", 6 } } },
    }, .{
        .{ .voices, "Pitch", .a, "Pitch" },
        .{ .voices, "Pitch", .b, "Pitch" },
        .{ .voices, "Pitch", .sub, "Pitch" },
        .{ .voices, "Pitch", .ladder, "Pitch" },
        .{ .voices, "Gate", .sub, "Start" },
        .{ .voices, "Gate", .sweep, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .sweep, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .wheel, "Depth" },
        .{ .voices, "Press", .ladder, "Cutoff" },
        .{ .sub, "Triangle", .wheel, "Osc B" },
        .{ .wheel, "Filter", .ladder, "Cutoff" },
        .{ .a, "Out", .ladder, "In" },
        .{ .b, "Out", .ladder, "In" },
        .{ .sweep, "Env", .ladder, "Cutoff" },
        .{ .ladder, "Out", .amp, "In" },
        .{ .sub, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};

/// The first MS oscillator resets the second, tuned a fifth above it.
/// The wheel fades in their ring product. The same envelope pushes the two
/// generations of MS filter apart at the start of a note.
pub const triton = Voice.About{
    .name = "Triton",
    .what = "Twin-filter sync lead",
    .words = "celestial vintage analog korg ms-20 korg-35 ota dual filter sync lead ring modulator mono legato",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 41 }, .{ "LEGATO", 1 }, .{ "KEEP", 2 } } },
        .a = Part{ .kind = .ms_vco, .set = &.{ .{ "SAW", 60 }, .{ "TRIANGLE", 25 }, .{ "CURVE", 33 } } },
        .b = Part{ .kind = .ms_vco, .set = &.{ .{ "TUNE", 7 }, .{ "SAW", 0 }, .{ "PULSE", 32 }, .{ "WIDTH", 36 }, .{ "PWM AMT", 53 } } },
        .ring = Part{ .kind = .ring_mod, .set = &.{ .{ "LEAK", 0 }, .{ "DRIVE DB", 5 } } },
        .wheel = Part{ .kind = .ba662, .set = &.{.{ "LEVEL", 69 }} },
        .sweep = Part{ .kind = .cem3310, .under = true, .set = &.{ .{ "ATTACK", 8 }, .{ "DECAY", 450 }, .{ "SUSTAIN", 21 }, .{ "RELEASE", 150 }, .{ "VELO", 58 }, .{ "KEY", 26 } } },
        .hold = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", 5 }, .{ "DECAY", 640 }, .{ "SUSTAIN", 78 }, .{ "RELEASE", 123 } } },
        .high = Part{ .kind = .korg35, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 185 }, .{ "RESO", 45 }, .{ "CV AMT", -28 }, .{ "KEY", 90 } } },
        .low = Part{ .kind = .korg35, .under = true, .set = &.{ .{ "CIRCUIT", 1 }, .{ "CUTOFF", 522 }, .{ "RESO", 53 }, .{ "CV AMT", 36 }, .{ "KEY", 52 }, .{ "DRIVE DB", 4 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 23 }, .{ "VELO", 43 } } },
    }, .{
        .{ .voices, "Pitch", .a, "Pitch" },
        .{ .voices, "Pitch", .b, "Pitch" },
        .{ .voices, "Pitch", .sweep, "Pitch" },
        .{ .voices, "Pitch", .high, "Pitch" },
        .{ .voices, "Pitch", .low, "Pitch" },
        .{ .voices, "Gate", .sweep, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .sweep, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .wheel, "CV" },
        .{ .voices, "Press", .low, "Cutoff" },
        .{ .a, "Saw", .b, "Sync" },
        .{ .a, "Triangle", .ring, "X" },
        .{ .b, "Pulse", .ring, "Y" },
        .{ .sweep, "Env", .b, "PWM" },
        .{ .ring, "Out", .wheel, "In" },
        .{ .wheel, "Out", .high, "In" },
        .{ .a, "Out", .high, "In" },
        .{ .b, "Out", .high, "In" },
        .{ .sweep, "Env", .high, "Cutoff" },
        .{ .sweep, "Env", .low, "Cutoff" },
        .{ .high, "Out", .low, "In" },
        .{ .low, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};
