//! Three takes on a 2600 cabinet. Each patch leaves the paths between the
//! oscillators, modulation sources, filter and two gain controls accessible.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
const build = Voice.build;

// A saw and a slightly sharp pulse over a low triangle, with pink noise at
// the fourth mixer input. The AR holds the body while the ADSR opens the
// ladder and adds a second, sharper accent through the exponential VCA.
pub const enceladus = Voice.About{
    .name = "Cardea6 Brass",
    .what = "Three-VCO brass",
    .words = "cabinets arp 2600 modular vintage analog brass mono lead bass glide saw pulse triangle noise ladder pwm",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "LEGATO", 1 }, .{ "GLIDE MS", 42 } } },
        .saw = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 100 }, .{ "AGE", 16 } } },
        .pulse = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 200 }, .{ "FINE", 7 }, .{ "WIDTH", 46 }, .{ "PWM AMT", -64 } } },
        .low = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 0 }, .{ "OCTAVE", -1 }, .{ "AGE", 12 } } },
        .air = Part{ .kind = .noise },
        .mix = Part{ .kind = .spillway, .under = true, .set = &.{ .{ "A", 61 }, .{ "B", 37 }, .{ "C", 45 }, .{ "D", 8 }, .{ "DRIVE DB", 3 }, .{ "BIAS", 9 }, .{ "LEVEL", 78 } } },
        .filter = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 460 }, .{ "RESO", 32 }, .{ "CV AMT", 38 }, .{ "KEY", 66 }, .{ "BASS", 44 }, .{ "AGE", 17 } } },
        .accent = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", 19 }, .{ "DECAY", 390 }, .{ "SUSTAIN", 33 }, .{ "RELEASE", 145 }, .{ "VELO", 74 } } },
        .hold = Part{ .kind = .geyser, .under = true, .set = &.{ .{ "ATTACK", 8 }, .{ "RELEASE", 184 }, .{ "CURVE", 47 } } },
        .amp = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 42 }, .{ "B", 22 }, .{ "VELO", 52 } } },
    }, .{
        .{ .voices, "Pitch", .saw, "Pitch" },
        .{ .voices, "Pitch", .pulse, "Pitch" },
        .{ .voices, "Pitch", .low, "Pitch" },
        .{ .voices, "Pitch", .filter, "Pitch" },
        .{ .voices, "Gate", .accent, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .accent, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .pulse, "PWM" },
        .{ .voices, "Mod", .mix, "Drive" },
        .{ .voices, "Press", .filter, "Cutoff" },
        .{ .saw, "Out", .mix, "A" },
        .{ .pulse, "Out", .mix, "B" },
        .{ .low, "Out", .mix, "C" },
        .{ .air, "Pink", .mix, "D" },
        .{ .mix, "Out", .filter, "In" },
        .{ .accent, "Env", .filter, "Cutoff" },
        .{ .filter, "Out", .amp, "A" },
        .{ .hold, "Env", .amp, "Lin" },
        .{ .accent, "Env", .amp, "Exp" },
    }),
};

// A triangle multiplied by its octave leaves a strong fundamental and odd
// partials. A short burst of the dry triangle speaks before the reed swells.
// The wheel changes the upper oscillator from triangle to saw.
pub const miranda = Voice.About{
    .name = "Cardea6 Reed",
    .what = "Ring-mod reed",
    .words = "cabinets arp 2600 modular vintage analog ring mod reed woodwind clarinet poly keys one shot",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 6 }, .{ "CARDS", 1 } } },
        .root = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 0 }, .{ "AGE", 0 } } },
        .upper = Part{ .kind = .discrete_vco, .set = &.{ .{ "OCTAVE", 1 }, .{ "SHAPE", 0 }, .{ "SHAPE AMT", 100 }, .{ "AGE", 0 } } },
        .ring = Part{ .kind = .ring_mod, .set = &.{ .{ "DRIVE DB", 6 }, .{ "LEAK", 0 } } },
        .filter = Part{ .kind = .ir3109, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 1440 }, .{ "RESO", 28 }, .{ "CV AMT", 22 }, .{ "KEY", 87 } } },
        .breath = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", 72 }, .{ "DECAY", 580 }, .{ "SUSTAIN", 76 }, .{ "RELEASE", 216 } } },
        .tongue = Part{ .kind = .geyser, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "ATTACK", 4 }, .{ "RELEASE", 158 }, .{ "CURVE", 26 }, .{ "VELO", 58 } } },
        .amp = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 47 }, .{ "B", 19 }, .{ "VELO", 67 }, .{ "PAN AMT", 31 } } },
    }, .{
        .{ .voices, "Pitch", .root, "Pitch" },
        .{ .voices, "Pitch", .upper, "Pitch" },
        .{ .voices, "Pitch", .filter, "Pitch" },
        .{ .voices, "Gate", .breath, "Gate" },
        .{ .voices, "Gate", .tongue, "Trig" },
        .{ .voices, "Velo", .tongue, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .upper, "Shape" },
        .{ .voices, "Press", .filter, "Cutoff" },
        .{ .voices, "Spread", .amp, "Pan" },
        .{ .root, "Out", .ring, "X" },
        .{ .upper, "Out", .ring, "Y" },
        .{ .ring, "Out", .filter, "In" },
        .{ .filter, "Out", .amp, "A" },
        .{ .root, "Out", .amp, "B" },
        .{ .breath, "Env", .amp, "Lin" },
        .{ .tongue, "Env", .amp, "Exp" },
    }),
};

// Each key starts its own repeating sweep. At the bottom of each sweep the
// end pulse samples a fresh voltage for the next pulse width and pan position.
pub const nereid = Voice.About{
    .name = "Cardea6 Tide",
    .what = "Tidal pulse pad",
    .words = "cabinets arp 2600 modular vintage analog poly pad pulse pwm sample and hold noise cycling stereo motion",
    .patch = build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 6 }, .{ "CARDS", 1 } } },
        .tide = Part{ .kind = .geyser, .set = &.{ .{ "MODE", 2 }, .{ "ATTACK", 98 }, .{ "RELEASE", 287 }, .{ "CURVE", 34 }, .{ "VELO", 46 } } },
        .foam = Part{ .kind = .noise, .set = &.{.{ "SLEW", 29 }} },
        .pulse = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 200 }, .{ "WIDTH", 48 }, .{ "PWM AMT", 76 }, .{ "AGE", 21 } } },
        .mix = Part{ .kind = .spillway, .under = true, .set = &.{ .{ "A", 58 }, .{ "B", 26 }, .{ "C", 13 }, .{ "DRIVE DB", 2 }, .{ "LEVEL", 73 } } },
        .filter = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 330 }, .{ "RESO", 49 }, .{ "CV AMT", 42 }, .{ "KEY", 76 }, .{ "MODE", 1 }, .{ "BASS", 38 } } },
        .swell = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", 124 }, .{ "DECAY", 1230 }, .{ "SUSTAIN", 78 }, .{ "RELEASE", 920 } } },
        .amp = Part{ .kind = .headwaters, .under = true, .set = &.{ .{ "A", 30 }, .{ "VELO", 58 }, .{ "PAN AMT", 58 } } },
    }, .{
        .{ .voices, "Pitch", .pulse, "Pitch" },
        .{ .voices, "Pitch", .filter, "Pitch" },
        .{ .voices, "Gate", .tide, "Gate" },
        .{ .voices, "Gate", .swell, "Gate" },
        .{ .voices, "Velo", .tide, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .tide, "Time" },
        .{ .voices, "Press", .filter, "Cutoff" },
        .{ .tide, "End", .foam, "Clock" },
        .{ .tide, "Env", .filter, "Cutoff" },
        .{ .foam, "Held", .pulse, "PWM" },
        .{ .foam, "Held", .amp, "Pan" },
        .{ .pulse, "Out", .mix, "A" },
        .{ .pulse, "Triangle", .mix, "B" },
        .{ .foam, "Pink", .mix, "C" },
        .{ .mix, "Out", .filter, "In" },
        .{ .filter, "Out", .amp, "A" },
        .{ .swell, "Env", .amp, "Lin" },
        .{ .swell, "Env", .amp, "Exp" },
    }),
};

pub const patch = Voice.About{ .name = "Cardea6", .what = "Matrix / Wire", .words = "arp 2500 2600 matrix semi modular analog 1047 4012 4072", .patch = build(.{
    .keys = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 4 }, .{ "GLIDE MS", 16 } } },
    .core = Part{ .kind = .cardea6, .under = true },
    .spring = Part{ .kind = .hot_spring, .under = true, .set = &.{ .{ "MIX", 100 }, .{ "DECAY S", 16 }, .{ "TONE HZ", 5100 } } },
    .mix = Part{ .kind = .mix, .under = true, .set = &.{ .{ "A", 88 }, .{ "B", 22 } } },
}, .{
    .{ .keys, "Pitch", .core, "Pitch" }, .{ .keys, "Gate", .core, "Gate" }, .{ .keys, "Velo", .core, "Velo" }, .{ .keys, "Mod", .core, "Wheel" }, .{ .keys, "Press", .core, "Press" },
    .{ .core, "Out", .spring, "In" },    .{ .core, "Out", .mix, "A" },      .{ .spring, "Out", .mix, "B" },
}) };
