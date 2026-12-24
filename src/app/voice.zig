//! What stands around an oscillator when it becomes an instrument. The parts of
//! old synthesizers get the filter, the envelope and the amplifier that they
//! were sold with, and settings to begin with. All of it is an ordinary patch.
const std = @import("std");
const Module = @import("../rack/module.zig");

pub const Setting = struct { []const u8, i32 };
pub const Part = struct { kind: Module.Kind, set: []const Setting = &.{} };
pub const Recipe = struct {
    voices: []const Setting = &.{},
    osc: []const Setting = &.{},
    /// Moves the width of the pulse.
    lfo: ?Part = null,
    /// In the order of the sound. The envelope only moves the last one.
    filters: []const Part,
    envelope: Part,
    /// If the amplifier has one of its own.
    second: ?Part = null,
    amp: Part,
};
/// The parts of GLIESE_710: a filter that opens from `cutoff` by `sweep` percent
/// of four octaves, and one envelope with these times and this sustain.
fn plain(osc: []const Setting, comptime filter: [3]i32, comptime envelope: [4]i32, comptime level: i32) Recipe {
    return .{
        .osc = osc,
        .filters = &.{.{ .kind = .filter, .set = &.{ .{ "CUTOFF", filter[0] }, .{ "RESO", filter[1] }, .{ "CV AMT", filter[2] }, .{ "KEY", if (filter[2] == 0) 0 else 40 } } }},
        .envelope = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", envelope[0] }, .{ "DECAY", envelope[1] }, .{ "SUSTAIN", envelope[2] }, .{ "RELEASE", envelope[3] } } },
        .amp = .{ .kind = .amp, .set = &.{.{ "LEVEL", level }} },
    };
}
pub fn of(osc: Module.Kind) Recipe {
    return switch (osc) {
        // One envelope for everything, and a slow triangle for the pulse.
        .juno_dco => .{
            .osc = &.{ .{ "SAW", 60 }, .{ "PULSE", 60 }, .{ "SUB", 35 }, .{ "WIDTH", 50 }, .{ "PWM AMT", 60 } },
            .lfo = .{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 60 } } },
            .filters = &.{.{ .kind = .ir3109, .set = &.{ .{ "CUTOFF", 700 }, .{ "RESO", 18 }, .{ "CV AMT", 32 }, .{ "KEY", 45 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 8 }, .{ "DECAY", 900 }, .{ "SUSTAIN", 55 }, .{ "RELEASE", 420 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 28 }} },
        },
        // One voice, whose notes slide where they overlap. Hard keys open the
        // filter further, and the amplifier falls slowly by itself.
        .acid_vco => .{
            .voices = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 70 }, .{ "LEGATO", 1 } },
            .filters = &.{.{ .kind = .diode_ladder, .set = &.{ .{ "CUTOFF", 260 }, .{ "RESO", 78 }, .{ "CV AMT", 46 }, .{ "KEY", 0 }, .{ "DRIVE DB", 3 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 420 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 420 }, .{ "VELO", 75 } } },
            .second = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 2800 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 12 } } },
            .amp = .{ .kind = .ba662, .set = &.{ .{ "LEVEL", 210 }, .{ "VELO", 45 } } },
        },
        // Highpass before lowpass, both of them able to scream.
        .ms_vco => .{
            .osc = &.{ .{ "SAW", 70 }, .{ "PULSE", 50 }, .{ "WIDTH", 35 } },
            .filters = &.{
                .{ .kind = .korg35, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 45 }, .{ "RESO", 35 }, .{ "CV AMT", 0 }, .{ "KEY", 0 } } },
                .{ .kind = .korg35, .set = &.{ .{ "CUTOFF", 500 }, .{ "RESO", 62 }, .{ "CV AMT", 40 }, .{ "KEY", 25 }, .{ "DRIVE DB", 3 } } },
            },
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 500 }, .{ "SUSTAIN", 35 }, .{ "RELEASE", 200 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 46 }} },
        },
        .cem3340 => .{
            .osc = &.{ .{ "SAW", 70 }, .{ "PULSE", 40 }, .{ "SUB", 35 }, .{ "WIDTH", 42 } },
            .filters = &.{.{ .kind = .ladder, .set = &.{ .{ "CUTOFF", 420 }, .{ "RESO", 32 }, .{ "CV AMT", 42 }, .{ "KEY", 40 }, .{ "DRIVE DB", 4 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 4 }, .{ "DECAY", 700 }, .{ "SUSTAIN", 40 }, .{ "RELEASE", 300 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 60 }} },
        },
        .analog => plain(&.{}, .{ 1000, 22, 55 }, .{ 5, 600, 45, 300 }, 55),
        .wavetable => plain(&.{}, .{ 1200, 20, 55 }, .{ 5, 500, 50, 300 }, 31),
        .space => plain(&.{}, .{ 1800, 12, 50 }, .{ 8, 900, 55, 400 }, 28),
        .terrain => plain(&.{}, .{ 1800, 12, 50 }, .{ 8, 900, 55, 400 }, 27),
        // These make their own harmonics come and go, so the filter stays open.
        .fm => plain(&.{ .{ "INDEX", 120 }, .{ "DECAY MS", 700 }, .{ "SUSTAIN", 20 } }, .{ 6000, 0, 25 }, .{ 2, 1200, 45, 350 }, 50),
        .arcade => plain(&.{.{ "INDEX", 60 }}, .{ 12000, 0, 0 }, .{ 1, 1500, 85, 300 }, 29),
        .granular => plain(&.{}, .{ 5000, 5, 25 }, .{ 120, 1000, 80, 900 }, 57),
        .string => plain(&.{ .{ "DECAY", 78 }, .{ "BRIGHT", 62 } }, .{ 9000, 0, 0 }, .{ 1, 6000, 70, 300 }, 60),
        .chip => plain(&.{}, .{ 12000, 0, 0 }, .{ 1, 300, 75, 30 }, 11),
        else => unreachable,
    };
}
/// What the instrument is called, for "Juno DCO" or "Analog osc".
pub fn name(osc: Module.Kind) []const u8 {
    const long = Module.describe(osc).name;
    for ([_][]const u8{ " osc", " VCO", " DCO" }) |end| if (std.mem.cutSuffix(u8, long, end)) |x| return x;
    return long;
}
