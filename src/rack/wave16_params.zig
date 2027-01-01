//! Stable parameter order. The matrix follows the front panel so a route
//! has the same address on every page and in saved automation.
const std = @import("std");
const Param = @import("module.zig").Param;
const Bank = @import("wave16_bank.zig");
pub const slots = 32;
pub const Id = enum {
    table_a,
    pos_a,
    tune_a,
    fine_a,
    level_a,
    warp_a,
    amount_a,
    table_b,
    pos_b,
    tune_b,
    fine_b,
    level_b,
    warp_b,
    amount_b,
    cross,
    depth,
    sub,
    noise,
    unison,
    detune,
    spread,
    voices,
    filter,
    cutoff,
    resonance,
    drive,
    env_depth,
    volume,
    attack,
    decay,
    sustain,
    release,
    mod_attack,
    mod_decay,
    mod_sustain,
    mod_release,
    shape1,
    rate1,
    shape2,
    rate2,
    bend,
    velocity,
    macro1,
    macro2,
};
pub const Source = enum { off, lfo1, lfo2, amp, env, velocity, key, wheel, pressure, slide, cv1, cv2, macro1, macro2, random, timbre };
pub const sources = [_][]const u8{ "Off", "LFO 1", "LFO 2", "Amp env", "Mod env", "Velocity", "Key track", "Wheel", "Pressure", "Slide", "CV X", "CV Y", "Macro 1", "Macro 2", "Random", "Timbre" };
pub const Dest = enum { pos_a, pos_b, amount_a, amount_b, cutoff, resonance, pitch, depth, level_a, level_b, pan, drive, volume };
pub const targets = [_][]const u8{ "A frame", "B frame", "A warp", "B warp", "Cutoff", "Resonance", "Pitch", "B to A", "A level", "B level", "Pan", "Drive", "Volume" };
pub const modes = [_][]const u8{ "Off", "Stretch", "Shift", "Comb", "Disperse" };
pub const shapes = [_][]const u8{ "Sine", "Triangle", "Saw", "Square" };
pub const cross_modes = [_][]const u8{ "Off", "TZFM", "Phase", "Ring" };
pub const filters = [_][]const u8{ "Low pass", "Band pass", "High pass", "Notch", "Bypass" };
pub const base = std.enums.values(Id).len;
pub const count = base + 3 * slots;
pub fn ix(id: Id) usize {
    return @backingInt(id);
}
pub fn route(i: usize) usize {
    return base + i * 3;
}
fn select(name: []const u8, labels: []const []const u8, start: i32) Param {
    return .{ .name = name, .labels = labels, .max = @intCast(labels.len - 1), .initial = start };
}
fn num(name: []const u8, lo: i32, hi: i32, x: i32) Param {
    return .{ .name = name, .min = lo, .max = hi, .initial = x };
}
fn log(name: []const u8, lo: i32, hi: i32, x: i32) Param {
    var n = num(name, lo, hi, x);
    n.log = true;
    return n;
}
fn pct(name: []const u8, x: i32) Param {
    return num(name, 0, 100, x);
}
fn hz(name: []const u8, x: i32) Param {
    var n = log(name, 1, 4000, x);
    n.digits = 2;
    return n;
}
pub const params = blk: {
    @setEvalBranchQuota(50000);
    var p: [count]Param = undefined;
    const front = std.enums.EnumArray(Id, Param).init(.{
        .table_a = select("A TABLE", &Bank.names, 1),
        .pos_a = num("A FRAME", 0, 1000, 370),
        .tune_a = num("A TUNE", -36, 36, 0),
        .fine_a = num("A FINE", -100, 100, 0),
        .level_a = pct("A LEVEL", 77),
        .warp_a = select("A WARP", &modes, 1),
        .amount_a = num("A AMOUNT", -100, 100, 18),
        .table_b = select("B TABLE", &Bank.names, 3),
        .pos_b = num("B FRAME", 0, 1000, 610),
        .tune_b = num("B TUNE", -36, 36, 12),
        .fine_b = num("B FINE", -100, 100, -6),
        .level_b = pct("B LEVEL", 36),
        .warp_b = select("B WARP", &modes, 0),
        .amount_b = num("B AMOUNT", -100, 100, 0),
        .cross = select("B TO A", &cross_modes, 2),
        .depth = pct("CROSS DEPTH", 7),
        .sub = pct("SUB", 15),
        .noise = pct("NOISE", 0),
        .unison = num("UNISON", 1, 4, 3),
        .detune = num("DETUNE", 0, 70, 11),
        .spread = pct("SPREAD", 78),
        .voices = .{ .name = "VOICES", .min = 1, .max = 16, .initial = 16, .fixed = true },
        .filter = select("FILTER", &filters, 0),
        .cutoff = log("CUTOFF", 20, 20000, 4100),
        .resonance = pct("RESONANCE", 22),
        .drive = pct("DRIVE", 18),
        .env_depth = num("FILTER ENV", -100, 100, 24),
        .volume = pct("VOLUME", 68),
        .attack = log("ATTACK", 1, 8000, 14),
        .decay = log("DECAY", 1, 8000, 620),
        .sustain = pct("SUSTAIN", 68),
        .release = log("RELEASE", 1, 12000, 450),
        .mod_attack = log("MOD ATTACK", 1, 8000, 90),
        .mod_decay = log("MOD DECAY", 1, 8000, 910),
        .mod_sustain = pct("MOD SUSTAIN", 24),
        .mod_release = log("MOD RELEASE", 1, 12000, 640),
        .shape1 = select("LFO 1 SHAPE", &shapes, 0),
        .rate1 = hz("LFO 1 HZ", 34),
        .shape2 = select("LFO 2 SHAPE", &shapes, 1),
        .rate2 = hz("LFO 2 HZ", 137),
        .bend = num("BEND", 0, 24, 2),
        .velocity = pct("VELOCITY", 76),
        .macro1 = pct("MACRO 1", 0),
        .macro2 = pct("MACRO 2", 0),
    });
    p[0..base].* = front.values;
    for (0..slots) |i| {
        const n = std.fmt.comptimePrint("MOD {d} ", .{i + 1});
        const at = route(i);
        p[at] = select(n ++ "FROM", &sources, switch (i) {
            0 => 1,
            1 => 4,
            2 => 7,
            3 => 12,
            4 => 13,
            else => 0,
        });
        p[at + 1] = select(n ++ "TO", &targets, switch (i) {
            1 => 1,
            2 => 4,
            3 => 2,
            4 => 7,
            else => 0,
        });
        p[at + 2] = num(n ++ "DEPTH", -100, 100, switch (i) {
            0 => 21,
            1 => 27,
            2 => 35,
            3 => 50,
            4 => 40,
            else => 0,
        });
    }
    break :blk p;
};
