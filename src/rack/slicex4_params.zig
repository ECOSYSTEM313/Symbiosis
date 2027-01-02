//! Steps are hidden, named module settings. The existing rack owns their undo,
//! project, preset and duplication paths. Each lock holds a value in native units.
const std = @import("std");
const Module = @import("module.zig");
const dsp = @import("fx").dsp;
const choice = dsp.choice;
const knob = dsp.knob;
const range = dsp.range;
const Param = Module.Param;
pub const Target = enum { slice, filter, spectrum, reverb, delay, glitch };
pub const titles = [_][]const u8{ "SLICE", "FILTER", "SPECTRUM", "REVERB", "DELAY", "GLITCH" };
pub const repeats = [_]usize{ 1, 2, 3, 4, 6, 8 };
pub const durations = [_]f32{ 0.125, 0.25, 0.375, 0.5, 0.75, 1, 2 };
pub const Id = enum {
    source,
    hold,
    mode,
    sensitivity,
    divisions,
    speed,
    swing,
    mix,
    volume,
    slice,
    pitch,
    level,
    roll,
    reverse,
    gate,
    play,
    fine,
    attack,
    decay,
    envelope,
    sustain,
    release,
    sticking,
    filter,
    cutoff,
    resonance,
    drive,
    env,
    fall,
    wave,
    sync,
    lfo_rate,
    lfo,
    spectrum,
    spectral,
    reverb,
    size,
    echo,
    delay,
    time,
    feedback,
    glitch,
    crunch,
    compress,
    chance,
    range,
    random,
    seed,
    // Glitch knobs: the chance that a step is mangled. CHAOS raises all of them.
    chaos,
    jump,
    stutter,
    flip,
    warp,
    bits,
    // Performance pads, in the order the panel shows them.
    fx_x4,
    fx_x8,
    fx_x16,
    fx_loop,
    fx_rev,
    fx_half,
    fx_oct,
    fx_stop,
    fx_scatter,
    fx_crush,
    fx_freeze,
    fx_throw,
    dest_a,
    length_a,
    mute_a,
    dest_b,
    length_b,
    mute_b,
    dest_c,
    length_c,
    mute_c,
    dest_d,
    length_d,
    mute_d,
};
pub fn ix(id: Id) usize {
    return @backingInt(id);
}
pub fn dest(row: usize) usize {
    return ix(.dest_a) + row * 3;
}
pub fn target(m: *const Module, row: usize) Target {
    return @fromBackingInt(@intCast(m.get(dest(row))));
}
pub fn controls(t: Target) []const Id {
    return switch (t) {
        .slice => &.{ .slice, .pitch, .level, .roll, .reverse, .gate },
        .filter => &.{ .filter, .cutoff, .resonance, .drive, .env, .fall },
        .spectrum => &.{ .spectrum, .spectral },
        .reverb => &.{ .reverb, .size },
        .delay => &.{ .echo, .delay, .time, .feedback },
        .glitch => &.{ .glitch, .crunch, .roll, .reverse, .pitch, .gate },
    };
}
pub const globals = std.enums.values(Id).len;
pub const none = -101;
pub const slots = 6;
pub const count = globals + 4 * 16 * (1 + slots);
pub fn cell(row: usize, step: usize) usize {
    return globals + (row * 16 + step) * (1 + slots);
}
pub fn lock(row: usize, step: usize, slot: usize) usize {
    return cell(row, step) + 1 + slot;
}
pub fn initial(id: Id, step: usize) i32 {
    return if (id == .slice) @intCast(step + 1) else params[ix(id)].initial;
}
pub fn value(m: *const Module, row: usize, step: usize, slot: usize, id: Id) i32 {
    const v = m.get(lock(row, step, slot));
    const spec = &params[ix(id)];
    if (v != none) return std.math.clamp(v, spec.min, spec.max);
    return if (id == .slice) initial(.slice, step) else m.nearest(ix(id));
}
pub const params = blk: {
    @setEvalBranchQuota(500000);
    var a: [count]Param = undefined;
    const base = [_]Param{
        choice("SOURCE", &.{ "Live", "Clip" }, 0),                                            dsp.toggle("HOLD", false),
        choice("SLICER", &.{ "Grid", "Transient" }, 0),                                       knob("SENS", 92),
        range("CUTS", 1, 64, 16),                                                             choice("RATE", &.{ "1/32", "1/16T", "1/16", "1/8T", "1/8", "1/4" }, 2),
        range("SWING", 50, 75, 50),                                                           knob("MIX", 100),
        knob("VOLUME", 100),                                                                  .{ .name = "SLICE", .min = 1, .max = 64, .initial = 1, .hidden = true },
        range("PITCH", -24, 24, 0),                                                           knob("LEVEL", 100),
        choice("ROLL", &.{ "Off", "x2", "x3", "x4", "x6", "x8" }, 0),                         dsp.toggle("REVERSE", false),
        range("GATE", 1, 100, 100),                                                           choice("PLAY", &.{ "Mono", "Poly", "Legato" }, 0),
        range("FINE", -100, 100, 0),                                                          dsp.curved("ATTACK", 1, 500, 1),
        dsp.curved("DECAY", 1, 2000, 96),                                                     choice("AMP ENV", &.{ "Gate", "AD", "ADSR" }, 0),
        knob("SUSTAIN", 70),                                                                  dsp.curved("RELEASE", 1, 2000, 55),
        choice("STICK", &.{ "Straight", "Paradiddle", "Para x2" }, 0),                        choice("FILTER", &.{ "LP", "HP", "BP" }, 1),
        dsp.curved("CUTOFF", 20, 20000, 194),                                                 knob("RES", 21),
        knob("DRIVE", 0),                                                                     dsp.tenths("ENV OCT", -60, 60, 40),
        dsp.curved("FALL MS", 1, 4000, 383),                                                  choice("WAVE", &.{ "Sine", "Triangle", "Saw", "Square" }, 0),
        choice("LFO CLOCK", &.{ "Free", "1/16", "1/8", "1/4", "1/2", "1 bar", "2 bars" }, 0), .{ .name = "LFO HZ", .min = 1, .max = 3000, .initial = 64, .digits = 2, .log = true },
        dsp.tenths("LFO OCT", -60, 60, 11),                                                   choice("SPECTRUM", &.{ "Freeze", "Smear", "Octave" }, 1),
        knob("SPECTRAL", 55),                                                                 knob("REVERB", 45),
        knob("SIZE", 49),                                                                     choice("ECHO", &.{ "Digital", "Tape", "Ping pong" }, 0),
        knob("DELAY", 56),                                                                    choice("TIME", &.{ "1/32", "1/16", "1/16D", "1/8", "1/8D", "1/4", "1/2" }, 1),
        knob("FEEDBACK", 69),                                                                 choice("GLITCH", &.{ "12b 26k", "Crush", "Gate" }, 0),
        knob("CRUNCH", 75),                                                                   knob("COMPRESS", 0),
        knob("RND PITCH", 0),                                                                 range("RND SPAN", 1, 24, 10),
        choice("RND MODE", &.{ "Up", "Bipolar" }, 1),                                         range("SEED", 1, 999, 7),
        knob("CHAOS", 0),                                                                     knob("JUMP", 0),
        knob("STUTTER", 0),                                                                   knob("FLIP", 0),
        knob("WARP", 0),                                                                      knob("BITS", 0),
        dsp.toggle("PAD X4", false),                                                          dsp.toggle("PAD X8", false),
        dsp.toggle("PAD X16", false),                                                         dsp.toggle("PAD LOOP", false),
        dsp.toggle("PAD REVERSE", false),                                                     dsp.toggle("PAD HALF", false),
        dsp.toggle("PAD OCTAVE", false),                                                      dsp.toggle("PAD STOP", false),
        dsp.toggle("PAD SCATTER", false),                                                     dsp.toggle("PAD CRUSH", false),
        dsp.toggle("PAD FREEZE", false),                                                      dsp.toggle("PAD THROW", false),
    };
    if (base.len != ix(.dest_a)) @compileError("Slice X4 parameter order");
    a[0..base.len].* = base;
    for ("ABCD", 0..) |letter, row| {
        const offset = dest(row);
        a[offset] = choice(&.{ letter, ' ', 'T', 'A', 'R', 'G', 'E', 'T' }, &titles, row);
        a[offset].fixed = true;
        a[offset].hidden = true;
        a[offset + 1] = range(std.fmt.comptimePrint("{c} LENGTH", .{letter}), 1, 16, 16);
        a[offset + 2] = dsp.toggle(std.fmt.comptimePrint("{c} MUTE", .{letter}), false);
        for (0..16) |step| {
            const start = cell(row, step);
            const on = switch (row) {
                0 => true,
                1 => step == 2 or step == 6 or step == 10 or step == 14,
                2 => step == 7 or step == 13,
                else => step == 3 or step == 11 or step == 15,
            };
            a[start] = .{ .name = std.fmt.comptimePrint("{c}{d:0>2} ON", .{ letter, step + 1 }), .max = 1, .initial = @intFromBool(on), .hidden = true };
            for (0..slots) |j| a[start + 1 + j] = .{ .name = std.fmt.comptimePrint("{c}{d:0>2} LOCK {d}", .{ letter, step + 1, j + 1 }), .min = none, .max = 20000, .initial = none, .hidden = true };
        }
    }
    a[lock(0, 13, 3)].initial = 3; // four hits on step 14
    a[lock(0, 7, 4)].initial = 1;
    a[lock(1, 6, 0)].initial = 0;
    a[lock(1, 6, 1)].initial = 1400;
    a[lock(1, 10, 0)].initial = 2;
    a[lock(1, 10, 1)].initial = 920;
    a[lock(2, 13, 0)].initial = 2;
    a[lock(3, 15, 0)].initial = 80;
    break :blk a;
};
