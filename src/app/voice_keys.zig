//! Two keyboard patches built from the rack's voice cards.
const Voice = @import("voice.zig");
const Part = Voice.Part;

/// A hard strike bends the saw toward a pulse while the diode ladder opens.
/// Overlap two keys to slide without striking either envelope again.
pub const slide_m3 = Voice.About{
    .name = "Slide M3",
    .what = "Sliding acid bass",
    .words = "mono monophonic analog bass synth acid 303 legato glide slide accent drive diode ladder sub pulse",
    .patch = Voice.build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "LEGATO", 1 }, .{ "GLIDE MS", 85 } } },
        .wave = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 100 }, .{ "SHAPE AMT", 67 }, .{ "WIDTH", 38 }, .{ "PWM AMT", -45 }, .{ "SUB", 34 }, .{ "AGE", 12 } } },
        .accent = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 260 }, .{ "SUSTAIN", 8 }, .{ "RELEASE", 90 }, .{ "VELO", 86 } } },
        .hold = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 660 }, .{ "SUSTAIN", 68 }, .{ "RELEASE", 60 } } },
        .filter = Part{ .kind = .diode_ladder, .under = true, .set = &.{ .{ "CUTOFF", 245 }, .{ "RESO", 68 }, .{ "CV AMT", 49 }, .{ "KEY", 30 }, .{ "DRIVE DB", 7 } } },
        .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 145 }, .{ "VELO", 55 }, .{ "DRIVE DB", 4 } } },
    }, .{
        .{ .voices, "Pitch", .wave, "Pitch" },
        .{ .voices, "Pitch", .filter, "Pitch" },
        .{ .voices, "Gate", .accent, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .accent, "Velo" },
        .{ .voices, "Velo", .amp, "Velo" },
        .{ .voices, "Mod", .wave, "PWM" },
        .{ .voices, "Mod", .filter, "Cutoff" },
        .{ .voices, "Press", .filter, "Cutoff" },
        .{ .accent, "Env", .wave, "Shape" },
        .{ .accent, "Env", .filter, "Cutoff" },
        .{ .wave, "Out", .filter, "In" },
        .{ .filter, "Out", .amp, "In" },
        .{ .hold, "Env", .amp, "CV" },
    }),
};

/// Eight keys with two oscillators apiece. The pulse widths move in opposite
/// directions. Each side has its own filter slope and pan, even on one key.
pub const drift_v8 = Voice.About{
    .name = "Drift V8",
    .what = "Stereo polysynth",
    .words = "polyphonic analog synth stereo detune dual oscillator motion pad keys brass strings pwm",
    .patch = Voice.build(.{
        .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 8 }, .{ "VIBRATO", 11 } } },
        .slow = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 29 } } },
        .a = Part{ .kind = .juno_dco, .set = &.{ .{ "FINE", -5 }, .{ "SAW", 62 }, .{ "PULSE", 33 }, .{ "SUB", 12 }, .{ "WIDTH", 41 }, .{ "PWM AMT", 32 } } },
        .b = Part{ .kind = .cem3340, .set = &.{ .{ "FINE", 5 }, .{ "SAW", 42 }, .{ "PULSE", 48 }, .{ "TRIANGLE", 18 }, .{ "WIDTH", 49 }, .{ "PWM AMT", -36 }, .{ "AGE", 14 } } },
        .sweep = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 32 }, .{ "DECAY", 1250 }, .{ "SUSTAIN", 36 }, .{ "RELEASE", 665 }, .{ "VELO", 57 } } },
        .hold = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 16 }, .{ "DECAY", 1600 }, .{ "SUSTAIN", 78 }, .{ "RELEASE", 740 } } },
        .low = Part{ .kind = .ir3109, .under = true, .set = &.{ .{ "MODE", 0 }, .{ "CUTOFF", 690 }, .{ "RESO", 25 }, .{ "CV AMT", 37 }, .{ "KEY", 59 } } },
        .high = Part{ .kind = .ir3109, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 540 }, .{ "RESO", 21 }, .{ "CV AMT", 42 }, .{ "KEY", 54 } } },
        .left = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 24 }, .{ "VELO", 49 }, .{ "PAN", -54 }, .{ "PAN AMT", 18 } } },
        .right = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 23 }, .{ "VELO", 49 }, .{ "PAN", 54 }, .{ "PAN AMT", 18 } } },
        .both = Part{ .kind = .mix, .under = true },
    }, .{
        .{ .voices, "Pitch", .a, "Pitch" },
        .{ .voices, "Pitch", .b, "Pitch" },
        .{ .voices, "Pitch", .low, "Pitch" },
        .{ .voices, "Pitch", .high, "Pitch" },
        .{ .voices, "Gate", .sweep, "Gate" },
        .{ .voices, "Gate", .hold, "Gate" },
        .{ .voices, "Velo", .sweep, "Velo" },
        .{ .voices, "Velo", .left, "Velo" },
        .{ .voices, "Velo", .right, "Velo" },
        .{ .voices, "Mod", .low, "Cutoff" },
        .{ .voices, "Mod", .high, "Cutoff" },
        .{ .voices, "Press", .low, "Cutoff" },
        .{ .voices, "Press", .high, "Cutoff" },
        .{ .voices, "Spread", .left, "Pan" },
        .{ .voices, "Spread", .right, "Pan" },
        .{ .slow, "Out", .a, "PWM" },
        .{ .slow, "Out", .b, "PWM" },
        .{ .sweep, "Env", .low, "Cutoff" },
        .{ .sweep, "Env", .high, "Cutoff" },
        .{ .a, "Out", .low, "In" },
        .{ .b, "Out", .high, "In" },
        .{ .low, "Out", .left, "In" },
        .{ .high, "Out", .right, "In" },
        .{ .hold, "Env", .left, "CV" },
        .{ .hold, "Env", .right, "CV" },
        .{ .left, "Out", .both, "A" },
        .{ .right, "Out", .both, "B" },
    }),
};

test {
    _ = @import("voice_keys_tests.zig");
}
