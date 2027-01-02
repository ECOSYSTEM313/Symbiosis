//! A drum machine on the drum lane. Eight instruments each have their own
//! groove, amount, chance and a curve that moves the chance over time. Like
//! every other part, a hit is a function of the seed and the step index, so
//! seeking, looping and exporting all hear the same evolution.
const std = @import("std");
const music = @import("chrono");
const Motion = @import("motion.zig");
const Kit = @This();

pub const count = 8;
pub const names = [count][]const u8{ "KICK", "SNARE", "CLAP", "CL HAT", "OP HAT", "PERC 1", "PERC 2", "RIDE" };
const kick = 0;
const snare = 1;
const clap = 2;
const closed = 3;
const open = 4;
const perc1 = 5;
const perc2 = 6;

/// How the chance travels between its full value and its low point.
pub const Shape = enum(u3) { steady, rise, fall, wave, drift, morph };
/// One to 32 bars.
pub const periods = 6;
/// A fill on the last beat of every loop, or every 2nd, 4th or 8th.
pub const fill_names = [_][]const u8{ "OFF", "EVERY LOOP", "2 LOOPS", "4 LOOPS", "8 LOOPS" };

pub const Voice = packed struct(u64) {
    key: u7 = 36,
    level: u7 = 100,
    mute: bool = false,
    solo: bool = false,
    length: u7 = 0, // zero follows the loop
    rotate: u6 = 0,
    shape: Shape = .steady,
    depth: u7 = 0,
    period: u3 = 2,
    pulses: u7 = 0, // Zero uses the preset. Accents are distributed over the pulses.
    accents: u7 = 0,
    reserved: u8 = 0,

    fn valid(v: Voice) bool {
        return v.reserved == 0 and v.level > 0 and v.length <= 64 and v.depth <= 100 and v.period < periods and v.pulses <= 64 and v.accents <= v.pulses;
    }

    pub fn span(v: Voice, p: Place) u8 {
        return if (v.length == 0) p.len else v.length;
    }

    /// Position already includes the voice and lane rotations.
    pub fn pulse(v: Voice, p: Place, pos: u8) enum { rest, hit, accent } {
        const len: i64 = v.span(p);
        const n: i64 = @min(v.pulses, len);
        if (!Motion.spread(n, len, 0, pos)) return .rest;
        const ordinal = @divTrunc(@as(i64, pos) * n, len);
        return if (Motion.spread(v.accents, n, 0, ordinal)) .accent else .hit;
    }
};
/// A step set by hand. Without one the groove decides.
pub const Step = packed struct(u24) {
    set: bool = false,
    on: bool = false,
    velocity: u7 = 100,
    chance: u4 = 10, // tenths
    repeats: u2 = 0,
    legacy_reserved: u1 = 0,
    pass: u3 = 0, // Zero-based pass within the instrument's cycle.
    cycle: u3 = 0, // Number of passes minus one. Zero plays every pass.
    reserved: u2 = 0,

    fn valid(s: Step) bool {
        if (!s.set) return s == Step{};
        return s.legacy_reserved == 0 and s.reserved == 0 and s.velocity > 0 and s.chance <= 10 and s.pass <= s.cycle;
    }
};

preset: u8 = 0, // zero leaves the lane to the older drum generators
fills: u8 = 0,
variation: u16 = 0,
amount: u8 = 0, // percent of steps taken from another take
voices: [count]Voice = @splat(.{}),
steps: [count][64]Step = @splat(@splat(.{})),

pub fn active(k: *const Kit) bool {
    return k.preset != 0;
}

/// Host controls of one pattern, as they sit in `Settings.drum`.
pub const Mod = enum(u5) { chance, evolve, rolls, ghosts };
pub const first_amount = 4;
pub const first_chance = first_amount + count;
comptime {
    std.debug.assert(first_chance + count == (music.Settings{}).drum.len);
}

const Line = struct {
    key: u7,
    velocity: u7 = 90,
    grids: []const []const u8 = &.{},
    amount: u7 = 50,
    chance: u7 = 100,
    shape: Shape = .steady,
    depth: u7 = 0,
    period: u3 = 2,
    length: u7 = 0,
};
pub const Preset = struct { name: []const u8, note: []const u8, rolls: u7 = 0, ghosts: u7 = 0, fills: u8 = 3, lines: [count]Line };

const four = [_][]const u8{ "9...9...9...9...", "9...9...9...9..3", "9...9...9..29...", "9...9..39...9.2." };
const backbeat = [_][]const u8{ "....9.......9...", "....9.......9..3", "....9..3....9..." };
const offbeat = [_][]const u8{ "..9...9...9...9.", "..9...9...9...93" };

/// Weights from 1 to 9 for each sixteenth. Keys stay between 36 and 51, the
/// sixteen pads an ordinary drum rack answers.
pub const presets = [_]Preset{
    .{ .name = "Off", .note = "", .lines = @splat(.{ .key = 36 }) },
    .{ .name = "Warehouse", .note = "Techno, rolling", .rolls = 12, .ghosts = 15, .lines = .{
        .{ .key = 36, .velocity = 120, .grids = &four },
        .{ .key = 38, .velocity = 70, .grids = &.{ ".......5..4....5", "..4....5......5.", ".......5.....4.." }, .chance = 75, .shape = .drift, .depth = 60, .period = 2 },
        .{ .key = 39, .velocity = 98, .grids = &.{ "....7.......7...", "............8...", "....7.......7..3" } },
        .{ .key = 42, .velocity = 74, .grids = &.{ "7.6.7.6.7.6.7.6.", "7565756575657565", "66.666.666.666.6" }, .chance = 95, .shape = .wave, .depth = 45, .period = 3 },
        .{ .key = 46, .velocity = 90, .grids = &offbeat },
        .{ .key = 37, .velocity = 76, .grids = &.{ "...7..6...7..5..", "..6..7..6..7..5.", "...6..7..6..7..5" }, .chance = 90, .shape = .morph, .depth = 45, .period = 2 },
        .{ .key = 45, .velocity = 80, .grids = &.{ ".......6......6.", "...6.......6....", "......6..6......" }, .chance = 80, .shape = .drift, .depth = 70, .period = 3 },
        .{ .key = 51, .velocity = 72, .grids = &.{ "..6...6...6...6.", "6...6...6...6..." }, .shape = .rise, .depth = 100, .period = 4 },
    } },
    .{ .name = "Minimal Tick", .note = "Wandering clicks", .rolls = 18, .ghosts = 30, .lines = .{
        .{ .key = 36, .velocity = 112, .grids = &four },
        .{ .key = 38, .velocity = 58, .grids = &.{ "......5....5....", "...5......5..4.." }, .chance = 60, .shape = .morph, .depth = 60, .period = 1 },
        .{ .key = 39, .velocity = 84, .grids = &.{ "............8...", "....7.......7..." } },
        .{ .key = 42, .velocity = 66, .grids = &.{ "..7...7...7...7.", "..7.5.7...7.5.7." }, .shape = .drift, .depth = 40, .period = 2 },
        .{ .key = 46, .velocity = 74, .grids = &.{ "..........7.....", "......7......." ++ ".." }, .chance = 80, .shape = .wave, .depth = 60, .period = 3 },
        .{ .key = 37, .velocity = 72, .grids = &.{ "7..6..7..6..", "6..7...6..7." }, .chance = 85, .shape = .morph, .depth = 55, .period = 1, .length = 12 },
        .{ .key = 44, .velocity = 58, .grids = &.{ "5.6.56.", "56.5..6" }, .chance = 75, .shape = .drift, .depth = 60, .period = 2, .length = 7 },
        .{ .key = 47, .velocity = 66, .grids = &.{ ".....6.......5..", ".6.......6......" }, .chance = 65, .shape = .drift, .depth = 80, .period = 3 },
    } },
    .{ .name = "Dub Techno", .note = "Deep, half empty", .rolls = 5, .ghosts = 20, .lines = .{
        .{ .key = 36, .velocity = 112, .grids = &.{ "9...9...9...9...", "9...9...9..29..." } },
        .{ .key = 38, .velocity = 54, .grids = &.{ "..........5.....", "......5.......4." }, .chance = 50, .shape = .drift, .depth = 80, .period = 3 },
        .{ .key = 39, .velocity = 78, .grids = &.{ "....7.......7...", "............7..." }, .chance = 90, .shape = .wave, .depth = 50, .period = 4 },
        .{ .key = 42, .velocity = 62, .grids = &.{ "5.6.5.6.5.6.5.6.", "..6.5.6...6.5.6." }, .shape = .wave, .depth = 60, .period = 3 },
        .{ .key = 46, .velocity = 76, .grids = &offbeat, .shape = .drift, .depth = 35, .period = 3 },
        .{ .key = 37, .velocity = 68, .grids = &.{ "...7......6.....", "......7......6.." }, .chance = 80, .shape = .morph, .depth = 50, .period = 3 },
        .{ .key = 45, .velocity = 62, .grids = &.{ ".....6.....", "..6....5..." }, .chance = 70, .shape = .drift, .depth = 70, .period = 3, .length = 11 },
        .{ .key = 51, .velocity = 58, .grids = &.{"..5...5...5...5."}, .shape = .rise, .depth = 100, .period = 5 },
    } },
    .{ .name = "Detroit", .note = "Shuffled groove", .rolls = 10, .ghosts = 20, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &four },
        .{ .key = 38, .velocity = 66, .grids = &.{ ".......5.5.....4", "..4....5..5....." }, .chance = 75, .shape = .drift, .depth = 50, .period = 2 },
        .{ .key = 39, .velocity = 102, .grids = &backbeat },
        .{ .key = 42, .velocity = 76, .grids = &.{ "75.675.675.675.6", "7565756575657565", "6.765.765.765.76" }, .shape = .wave, .depth = 35, .period = 2 },
        .{ .key = 46, .velocity = 88, .grids = &.{ "..8...8...8...8.", "......8.......8." } },
        .{ .key = 37, .velocity = 76, .grids = &.{ "...7..7....7....", "..7....7..7....." }, .chance = 90, .shape = .morph, .depth = 40, .period = 2 },
        .{ .key = 47, .velocity = 78, .grids = &.{ ".........6..6...", "..6..........6.." }, .chance = 75, .shape = .drift, .depth = 70, .period = 3 },
        .{ .key = 51, .velocity = 76, .grids = &.{ "7.6.7.6.7.6.7.6.", "7..67..67..67..6" }, .shape = .rise, .depth = 100, .period = 3 },
    } },
    .{ .name = "Acid Drive", .note = "Hard and open", .rolls = 20, .ghosts = 10, .lines = .{
        .{ .key = 36, .velocity = 121, .grids = &four },
        .{ .key = 38, .velocity = 84, .grids = &.{ "..............56", "..........5...5." }, .chance = 80, .shape = .rise, .depth = 70, .period = 2 },
        .{ .key = 39, .velocity = 104, .grids = &backbeat },
        .{ .key = 42, .velocity = 78, .grids = &.{ "7.6.7.6.7.6.7.6.", "7676767676767676" }, .shape = .wave, .depth = 30, .period = 2 },
        .{ .key = 46, .velocity = 96, .grids = &offbeat },
        .{ .key = 37, .velocity = 78, .grids = &.{ "...7..7...7..7..", ".......7..7....." }, .chance = 90, .shape = .morph, .depth = 45, .period = 1 },
        .{ .key = 50, .velocity = 84, .grids = &.{ "......5.....5..5", "...5......5....." }, .chance = 70, .shape = .drift, .depth = 75, .period = 2 },
        .{ .key = 51, .velocity = 80, .grids = &.{"..7...7...7...7."}, .shape = .rise, .depth = 100, .period = 3 },
    } },
    .{ .name = "Electro Pulse", .note = "Broken machine", .rolls = 22, .ghosts = 12, .lines = .{
        .{ .key = 36, .velocity = 120, .grids = &.{ "9.....7...9.....", "9.....8.6.9...6.", "9..7......9..7.." } },
        .{ .key = 38, .velocity = 106, .grids = &.{ "....9.......9...", "....9.......9..5" } },
        .{ .key = 39, .velocity = 88, .grids = &.{ "............7...", "....6.......6..." }, .chance = 80, .shape = .drift, .depth = 50, .period = 2 },
        .{ .key = 42, .velocity = 78, .grids = &.{ "7.7.7.7.7.7.7.7.", "7.767.767.767.76", "7676.6767676.676" }, .shape = .morph, .depth = 30, .period = 1 },
        .{ .key = 46, .velocity = 88, .grids = &.{ "..............8.", "......7.......7." }, .shape = .wave, .depth = 40, .period = 2 },
        .{ .key = 37, .velocity = 80, .grids = &.{ "..7..7..7..7..7.", "...7..7...7..7.." }, .chance = 88, .shape = .drift, .depth = 60, .period = 2 },
        .{ .key = 43, .velocity = 90, .grids = &.{ ".......6.....6.6", "...6.......6...." }, .chance = 75, .shape = .morph, .depth = 70, .period = 1 },
        .{ .key = 51, .velocity = 76, .grids = &.{ "7..7..7..7..7.7.", "..7..7....7..7.." }, .chance = 85, .shape = .rise, .depth = 90, .period = 3 },
    } },
    .{ .name = "Classic House", .note = "Clap and open hat", .rolls = 8, .ghosts = 18, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &four },
        .{ .key = 38, .velocity = 64, .grids = &.{ ".......5.......5", ".......5..4....." }, .chance = 75, .shape = .drift, .depth = 50, .period = 2 },
        .{ .key = 39, .velocity = 104, .grids = &backbeat },
        .{ .key = 42, .velocity = 72, .grids = &.{ "7.6.7.6.7.6.7.6.", "75.675.675.675.6", "5.765.765.765.76" }, .shape = .wave, .depth = 35, .period = 2 },
        .{ .key = 46, .velocity = 92, .grids = &offbeat },
        .{ .key = 37, .velocity = 76, .grids = &.{ "...7..7...7.....", "..7..7....7..7..", "7..7..7...7.7..." }, .chance = 92, .shape = .morph, .depth = 35, .period = 2 },
        .{ .key = 48, .velocity = 78, .grids = &.{ "...6..6....6..6.", "......6..6....6." }, .chance = 80, .shape = .drift, .depth = 65, .period = 3 },
        .{ .key = 51, .velocity = 72, .grids = &.{"..6...6...6...6."}, .shape = .rise, .depth = 100, .period = 4 },
    } },
    .{ .name = "Deep Swing", .note = "Soft, laid back", .rolls = 6, .ghosts = 28, .lines = .{
        .{ .key = 36, .velocity = 106, .grids = &.{ "9...9...9...9...", "9...9...9..39..." } },
        .{ .key = 38, .velocity = 56, .grids = &.{ ".......5..4.....", "..4....5.......5" }, .chance = 70, .shape = .drift, .depth = 55, .period = 3 },
        .{ .key = 39, .velocity = 88, .grids = &backbeat },
        .{ .key = 42, .velocity = 64, .grids = &.{ "..7...7...7...7.", "6.7.6.7.6.7.6.7." }, .shape = .wave, .depth = 35, .period = 3 },
        .{ .key = 46, .velocity = 76, .grids = &.{ "......7.......7.", "..7.......7....." }, .shape = .drift, .depth = 40, .period = 3 },
        .{ .key = 37, .velocity = 70, .grids = &.{ "...7......7..7..", "......7..7......" }, .chance = 88, .shape = .morph, .depth = 40, .period = 2 },
        .{ .key = 44, .velocity = 56, .grids = &.{ "6766676667666766", "66.666.666.666.6" }, .shape = .wave, .depth = 45, .period = 2 },
        .{ .key = 48, .velocity = 66, .grids = &.{ "...6..6......6..", ".6....6...6....." }, .chance = 75, .shape = .drift, .depth = 70, .period = 3 },
    } },
    .{ .name = "Trance Drive", .note = "Builds over bars", .rolls = 10, .ghosts = 6, .lines = .{
        .{ .key = 36, .velocity = 121, .grids = &.{"9...9...9...9..."} },
        .{ .key = 38, .velocity = 80, .grids = &.{ "..............55", "............5.5." }, .chance = 80, .shape = .rise, .depth = 90, .period = 3 },
        .{ .key = 39, .velocity = 102, .grids = &.{"....9.......9..."} },
        .{ .key = 42, .velocity = 74, .grids = &.{ "7676767676767676", "77.777.777.777.7" }, .shape = .rise, .depth = 50, .period = 2 },
        .{ .key = 46, .velocity = 96, .grids = &offbeat },
        .{ .key = 37, .velocity = 70, .grids = &.{ "...6..6...6..6..", ".6..6..6..6..6.." }, .chance = 85, .shape = .morph, .depth = 40, .period = 2 },
        .{ .key = 45, .velocity = 78, .grids = &.{ "..........6..6.6", "......6.......6." }, .chance = 75, .shape = .rise, .depth = 90, .period = 2 },
        .{ .key = 51, .velocity = 80, .grids = &.{"7.6.7.6.7.6.7.6."}, .shape = .rise, .depth = 100, .period = 3 },
    } },
    .{ .name = "Big Break", .note = "Chopped and loud", .rolls = 18, .ghosts = 35, .lines = .{
        .{ .key = 36, .velocity = 118, .grids = &.{ "9.7.......79....", "9.8......7.9..5.", "9..7..7...8....." } },
        .{ .key = 38, .velocity = 108, .grids = &.{ "....9..5.5..9..5", "....9..6....9...", "....9....6..9.5." }, .shape = .steady },
        .{ .key = 39, .velocity = 80, .grids = &.{ "............6...", "....6..........." }, .chance = 60, .shape = .drift, .depth = 60, .period = 2 },
        .{ .key = 42, .velocity = 78, .grids = &.{ "7.7.7.7.7.7.7.7.", "7.767.7.7.767.7." }, .shape = .wave, .depth = 25, .period = 2 },
        .{ .key = 46, .velocity = 88, .grids = &.{ "......7.........", "..........7...7." }, .chance = 90, .shape = .morph, .depth = 45, .period = 1 },
        .{ .key = 37, .velocity = 70, .grids = &.{ "...6.......6....", ".6.....6........" }, .chance = 75, .shape = .drift, .depth = 65, .period = 2 },
        .{ .key = 45, .velocity = 88, .grids = &.{ ".............6.6", ".......6......6." }, .chance = 70, .shape = .morph, .depth = 70, .period = 1 },
        .{ .key = 51, .velocity = 78, .grids = &.{"7...7...7...7..."}, .shape = .rise, .depth = 100, .period = 3 },
    } },
    .{ .name = "Jungle Roller", .note = "Fast and restless", .rolls = 28, .ghosts = 45, .lines = .{
        .{ .key = 36, .velocity = 118, .grids = &.{ "9.........9.....", "9.7.......9.....", "9.....6...9..5.." } },
        .{ .key = 38, .velocity = 110, .grids = &.{ "....9..6.5..9...", "....9.......9..6", "....9..6....9.6." } },
        .{ .key = 40, .velocity = 64, .grids = &.{ ".......5.5.....5", "..5......5....5." }, .chance = 75, .shape = .morph, .depth = 60, .period = 1 },
        .{ .key = 42, .velocity = 76, .grids = &.{ "7.7.7.7.7.7.7.7.", "7.7.6.7.7.7.6.76" }, .shape = .wave, .depth = 25, .period = 2 },
        .{ .key = 46, .velocity = 82, .grids = &.{ "......7.......6.", "..........7....." }, .chance = 85, .shape = .drift, .depth = 55, .period = 2 },
        .{ .key = 37, .velocity = 72, .grids = &.{ "...6..6....6....", ".6.....6.6......" }, .chance = 75, .shape = .morph, .depth = 70, .period = 1 },
        .{ .key = 48, .velocity = 80, .grids = &.{ "..6....6..6..6..", "...6..6....6...6" }, .chance = 70, .shape = .drift, .depth = 75, .period = 2 },
        .{ .key = 51, .velocity = 76, .grids = &.{ "7...7...7...7...", "7.5.7.5.7.5.7.5." }, .shape = .rise, .depth = 100, .period = 3 },
    } },
    .{ .name = "Boom Bap", .note = "Dusty and loose", .rolls = 8, .ghosts = 35, .lines = .{
        .{ .key = 36, .velocity = 114, .grids = &.{ "9......7..8.....", "9.6.......9..6..", "9..6...7..8....." } },
        .{ .key = 38, .velocity = 108, .grids = &.{ "....9.......9...", "....9.......9..4" } },
        .{ .key = 39, .velocity = 78, .grids = &.{ "............6...", "....6.......6..." }, .chance = 75, .shape = .drift, .depth = 50, .period = 2 },
        .{ .key = 42, .velocity = 76, .grids = &.{ "7.7.7.7.7.7.7.7.", "7.7.7.757.7.7.75" }, .shape = .wave, .depth = 25, .period = 2 },
        .{ .key = 46, .velocity = 78, .grids = &.{ ".......7........", "..............7." }, .chance = 80, .shape = .morph, .depth = 40, .period = 2 },
        .{ .key = 37, .velocity = 64, .grids = &.{ "...6.......6..6.", "......6..6......" }, .chance = 65, .shape = .drift, .depth = 70, .period = 2 },
        .{ .key = 44, .velocity = 54, .grids = &.{"6.6.6.6.6.6.6.6."}, .chance = 80, .shape = .wave, .depth = 60, .period = 3 },
        .{ .key = 49, .velocity = 70, .grids = &.{"7..............."}, .chance = 60, .shape = .fall, .depth = 100, .period = 2 },
    } },
    .{ .name = "Trap Hats", .note = "Rolls that build", .rolls = 55, .ghosts = 8, .lines = .{
        .{ .key = 36, .velocity = 120, .grids = &.{ "9.....7...8.....", "9..7......8..7..", "9......7..8...6." } },
        .{ .key = 38, .velocity = 72, .grids = &.{ "..............5.", "...........5...5" }, .chance = 70, .shape = .morph, .depth = 60, .period = 1 },
        .{ .key = 39, .velocity = 110, .grids = &.{"........9......."} },
        .{ .key = 42, .velocity = 80, .grids = &.{ "7.7.7.7.7.7.7.7.", "7.7.7676.7.77.7." }, .shape = .wave, .depth = 30, .period = 1 },
        .{ .key = 46, .velocity = 84, .grids = &.{ "..........7.....", "..............7." }, .chance = 80, .shape = .drift, .depth = 50, .period = 2 },
        .{ .key = 37, .velocity = 78, .grids = &.{ "...6..6.....6...", "......6....6..6." }, .chance = 80, .shape = .morph, .depth = 60, .period = 1 },
        .{ .key = 43, .velocity = 86, .grids = &.{ "............6.66", ".....6.....6...." }, .chance = 60, .shape = .drift, .depth = 80, .period = 2 },
        .{ .key = 49, .velocity = 74, .grids = &.{"7..............."}, .chance = 50, .shape = .fall, .depth = 100, .period = 2 },
    } },
    .{ .name = "UK Garage", .note = "Shuffled two step", .rolls = 14, .ghosts = 35, .lines = .{
        .{ .key = 36, .velocity = 114, .grids = &.{ "9.........8.....", "9.....6...8.....", "9......6..8..5.." } },
        .{ .key = 38, .velocity = 104, .grids = &.{"....9.......9..."} },
        .{ .key = 39, .velocity = 82, .grids = &.{ "....6.......6..5", "............7..." }, .chance = 80, .shape = .drift, .depth = 45, .period = 2 },
        .{ .key = 42, .velocity = 74, .grids = &.{ "7.67.67.7.67.67.", "..76..76..76..76", "7.7.67.77.7.67.7" }, .shape = .morph, .depth = 30, .period = 1 },
        .{ .key = 46, .velocity = 86, .grids = &.{ "..7...7...7...7.", "......8.......7." }, .chance = 92, .shape = .wave, .depth = 35, .period = 2 },
        .{ .key = 37, .velocity = 76, .grids = &.{ "...7...7.7.....7", ".......7..7..7.." }, .chance = 85, .shape = .morph, .depth = 55, .period = 1 },
        .{ .key = 47, .velocity = 76, .grids = &.{ "......6..6......", "...6..........6." }, .chance = 70, .shape = .drift, .depth = 70, .period = 2 },
        .{ .key = 44, .velocity = 56, .grids = &.{"6666666666666666"}, .chance = 85, .shape = .wave, .depth = 60, .period = 2 },
    } },
    .{ .name = "Footwork", .note = "Frantic triplets", .rolls = 24, .ghosts = 20, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &.{ "9..8..8.9..8..8.", "9..8..7.8..7..7.", "9..8..8...8..8.." } },
        .{ .key = 38, .velocity = 98, .grids = &.{ "............9...", "....6.......9..." } },
        .{ .key = 39, .velocity = 96, .grids = &.{ "....8.......8...", "............8..6" }, .chance = 92, .shape = .drift, .depth = 35, .period = 1 },
        .{ .key = 42, .velocity = 76, .grids = &.{ "..7...7...7...7.", "7.7.7.7.7.7.7.7." }, .shape = .wave, .depth = 35, .period = 1 },
        .{ .key = 46, .velocity = 80, .grids = &.{"......7.......7."}, .chance = 85, .shape = .morph, .depth = 50, .period = 1 },
        .{ .key = 37, .velocity = 80, .grids = &.{ "7..7..7.7..7..7.", ".7..7..7.7..7..7" }, .chance = 85, .shape = .morph, .depth = 60, .period = 1 },
        .{ .key = 45, .velocity = 88, .grids = &.{ "..6..6..6..6..6.", "...6..6....6..6." }, .chance = 75, .shape = .drift, .depth = 70, .period = 1 },
        .{ .key = 51, .velocity = 70, .grids = &.{"7...7...7...7..."}, .shape = .rise, .depth = 100, .period = 3 },
    } },
    .{ .name = "Gated Snare", .note = "Synthwave, big", .rolls = 5, .ghosts = 5, .fills = 3, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &.{ "9.......9.......", "9.......9.7.....", "9...9...9...9..." } },
        .{ .key = 38, .velocity = 116, .grids = &.{"....9.......9..."} },
        .{ .key = 39, .velocity = 84, .grids = &.{"....7.......7..."}, .chance = 85, .shape = .wave, .depth = 60, .period = 3 },
        .{ .key = 42, .velocity = 72, .grids = &.{ "7.7.7.7.7.7.7.7.", "7676767676767676" }, .shape = .wave, .depth = 25, .period = 3 },
        .{ .key = 46, .velocity = 82, .grids = &.{ "..............7.", "......7.......7." }, .shape = .drift, .depth = 35, .period = 2 },
        .{ .key = 50, .velocity = 92, .grids = &.{ "..........6..6..", ".............66." }, .chance = 70, .shape = .rise, .depth = 85, .period = 2 },
        .{ .key = 45, .velocity = 94, .grids = &.{ "..............66", "...........6..6." }, .chance = 70, .shape = .rise, .depth = 85, .period = 2 },
        .{ .key = 49, .velocity = 84, .grids = &.{"8..............."}, .shape = .fall, .depth = 100, .period = 3 },
    } },
    .{ .name = "Tribal", .note = "Toms in odd loops", .rolls = 14, .ghosts = 25, .lines = .{
        .{ .key = 36, .velocity = 114, .grids = &four },
        .{ .key = 43, .velocity = 88, .grids = &.{ "7..7..7..7..", "7...7.7...7." }, .chance = 92, .shape = .morph, .depth = 35, .period = 2, .length = 12 },
        .{ .key = 39, .velocity = 86, .grids = &.{ "............7...", "....6.......6..." }, .chance = 85, .shape = .drift, .depth = 50, .period = 3 },
        .{ .key = 42, .velocity = 66, .grids = &.{ "..7...7...7...7.", "6.7.6.7.6.7.6.7." }, .shape = .wave, .depth = 35, .period = 2 },
        .{ .key = 46, .velocity = 76, .grids = &offbeat, .shape = .wave, .depth = 50, .period = 3 },
        .{ .key = 47, .velocity = 84, .grids = &.{ ".7..7.7..7", "..7.7..7.7" }, .chance = 88, .shape = .drift, .depth = 50, .period = 2, .length = 10 },
        .{ .key = 48, .velocity = 82, .grids = &.{ "...7..7...7.....7..7....", "......7..7....7...7....." }, .chance = 85, .shape = .morph, .depth = 50, .period = 2, .length = 24 },
        .{ .key = 44, .velocity = 60, .grids = &.{"7666766676667666"}, .shape = .wave, .depth = 45, .period = 2 },
    } },
    .{ .name = "Afro Groove", .note = "Bell and shaker", .rolls = 10, .ghosts = 25, .lines = .{
        .{ .key = 36, .velocity = 112, .grids = &.{ "9...9...9...9...", "9...8..69...8..." } },
        .{ .key = 38, .velocity = 72, .grids = &.{ "...7......7.....", "...7......7..5.." }, .chance = 90, .shape = .drift, .depth = 35, .period = 2 },
        .{ .key = 39, .velocity = 88, .grids = &.{ "............8...", "....7.......7..." } },
        .{ .key = 42, .velocity = 64, .grids = &.{ "7667766776677667", "7.677.677.677.67" }, .shape = .wave, .depth = 35, .period = 2 },
        .{ .key = 46, .velocity = 76, .grids = &offbeat, .shape = .drift, .depth = 40, .period = 2 },
        .{ .key = 37, .velocity = 82, .grids = &.{ "8..8..8...8.8...", "8..8...8..8.8..." }, .shape = .morph, .depth = 20, .period = 3 },
        .{ .key = 48, .velocity = 84, .grids = &.{ "..7..7.7..7..7..", ".7.7..7...7..7.7" }, .chance = 85, .shape = .morph, .depth = 55, .period = 1 },
        .{ .key = 51, .velocity = 64, .grids = &.{"7.6.67.6.67.6.6."}, .chance = 85, .shape = .rise, .depth = 90, .period = 3 },
    } },
    .{ .name = "Dembow", .note = "Reggaeton snap", .rolls = 14, .ghosts = 10, .lines = .{
        .{ .key = 36, .velocity = 118, .grids = &.{ "9...9...9...9...", "9...8...9...8.5." } },
        .{ .key = 38, .velocity = 104, .grids = &.{"...9..9....9..9."} },
        .{ .key = 39, .velocity = 72, .grids = &.{ "......6.......6.", "...6.......6...." }, .chance = 75, .shape = .drift, .depth = 60, .period = 2 },
        .{ .key = 42, .velocity = 70, .grids = &.{ "7.7.7.7.7.7.7.7.", "..7...7...7...7." }, .shape = .wave, .depth = 35, .period = 2 },
        .{ .key = 46, .velocity = 78, .grids = &.{"..............7."}, .chance = 80, .shape = .morph, .depth = 50, .period = 1 },
        .{ .key = 37, .velocity = 74, .grids = &.{ ".7...7...7...7..", "..7..7....7..7.." }, .chance = 75, .shape = .morph, .depth = 60, .period = 1 },
        .{ .key = 47, .velocity = 84, .grids = &.{ ".............6.6", ".........6..6..." }, .chance = 65, .shape = .drift, .depth = 75, .period = 2 },
        .{ .key = 44, .velocity = 58, .grids = &.{"7676767676767676"}, .shape = .rise, .depth = 90, .period = 3 },
    } },
    .{ .name = "Dust", .note = "Sparse and loose", .rolls = 6, .ghosts = 40, .fills = 0, .lines = .{
        .{ .key = 36, .velocity = 86, .grids = &.{ "9...............", "9.........6....." }, .chance = 90, .shape = .drift, .depth = 35, .period = 3 },
        .{ .key = 38, .velocity = 46, .grids = &.{ "..........6.....", "......6.....6..." }, .chance = 45, .shape = .drift, .depth = 80, .period = 3 },
        .{ .key = 39, .velocity = 50, .grids = &.{"............7..."}, .chance = 55, .shape = .wave, .depth = 70, .period = 4 },
        .{ .key = 42, .velocity = 48, .grids = &.{ "..7...6...7...6.", "....6...7....6.." }, .chance = 70, .shape = .morph, .depth = 60, .period = 2 },
        .{ .key = 46, .velocity = 54, .grids = &.{ "..........7.....", "..............7." }, .chance = 60, .shape = .drift, .depth = 75, .period = 3 },
        .{ .key = 37, .velocity = 54, .grids = &.{ "7....6..7....", "..7....6....6" }, .chance = 60, .shape = .morph, .depth = 70, .period = 2, .length = 13 },
        .{ .key = 45, .velocity = 56, .grids = &.{ "....6......", ".......6..." }, .chance = 55, .shape = .drift, .depth = 80, .period = 3, .length = 11 },
        .{ .key = 51, .velocity = 50, .grids = &.{"7.......6......."}, .chance = 70, .shape = .wave, .depth = 80, .period = 3 },
    } },
    .{ .name = "Disco", .note = "Open hat upbeats", .rolls = 8, .ghosts = 16, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &.{"9...9...9...9..3"} },
        .{ .key = 38, .velocity = 108, .grids = &.{"....9.......9..."} },
        .{ .key = 39, .velocity = 87, .grids = &.{"....7.......7..4"}, .shape = .rise, .depth = 48, .period = 2, .chance = 88 },
        .{ .key = 42, .velocity = 74, .grids = &.{"7675767576757675"}, .shape = .drift, .depth = 48, .period = 2, .chance = 100 },
        .{ .key = 46, .velocity = 84, .grids = &.{"..9...9...9...9."}, .shape = .wave, .depth = 48, .period = 2, .chance = 92 },
        .{ .key = 37, .velocity = 72, .grids = &.{"...6...7...6...7"}, .shape = .rise, .depth = 48, .period = 2, .chance = 82 },
        .{ .key = 45, .velocity = 87, .grids = &.{".............6.7"}, .shape = .drift, .depth = 48, .period = 2, .chance = 68 },
        .{ .key = 51, .velocity = 69, .grids = &.{"8...6...8..6...."}, .shape = .wave, .depth = 48, .period = 2, .chance = 85 },
    } },
    .{ .name = "Funk", .note = "Ghosts and gaps", .rolls = 10, .ghosts = 48, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &.{"9..6..8...7..8.."} },
        .{ .key = 38, .velocity = 108, .grids = &.{"....9..4.4..9..4"} },
        .{ .key = 39, .velocity = 87, .grids = &.{"............7..."}, .shape = .rise, .depth = 48, .period = 2, .chance = 88 },
        .{ .key = 42, .velocity = 74, .grids = &.{"8585758485758584"}, .shape = .drift, .depth = 48, .period = 2, .chance = 100 },
        .{ .key = 46, .velocity = 84, .grids = &.{"......7.......7."}, .shape = .wave, .depth = 48, .period = 2, .chance = 92 },
        .{ .key = 37, .velocity = 72, .grids = &.{"..7..6...7.6...."}, .shape = .rise, .depth = 48, .period = 2, .chance = 82 },
        .{ .key = 45, .velocity = 87, .grids = &.{".......7.....7.."}, .shape = .drift, .depth = 48, .period = 2, .chance = 68 },
        .{ .key = 51, .velocity = 69, .grids = &.{"8.........7....."}, .shape = .wave, .depth = 48, .period = 2, .chance = 85 },
    } },
    .{ .name = "One Drop", .note = "Kick on three", .rolls = 4, .ghosts = 16, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &.{"........9......."} },
        .{ .key = 38, .velocity = 108, .grids = &.{"........9......4"} },
        .{ .key = 39, .velocity = 87, .grids = &.{"........6......."}, .shape = .rise, .depth = 48, .period = 2, .chance = 88 },
        .{ .key = 42, .velocity = 74, .grids = &.{"7.6.8.6.7.6.8.6."}, .shape = .drift, .depth = 48, .period = 2, .chance = 100 },
        .{ .key = 46, .velocity = 84, .grids = &.{"......7.......7."}, .shape = .wave, .depth = 48, .period = 2, .chance = 92 },
        .{ .key = 37, .velocity = 72, .grids = &.{"...5..7....5..7."}, .shape = .rise, .depth = 48, .period = 2, .chance = 82 },
        .{ .key = 45, .velocity = 87, .grids = &.{".............7.6"}, .shape = .drift, .depth = 48, .period = 2, .chance = 68 },
        .{ .key = 51, .velocity = 69, .grids = &.{"..7...7...7...7."}, .shape = .wave, .depth = 48, .period = 2, .chance = 85 },
    } },
    .{ .name = "Liquid DnB", .note = "Broken two step", .rolls = 24, .ghosts = 34, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &.{"9.........9....5"} },
        .{ .key = 38, .velocity = 108, .grids = &.{"....9..4....9..."} },
        .{ .key = 39, .velocity = 87, .grids = &.{"....7.......7..."}, .shape = .rise, .depth = 48, .period = 2, .chance = 88 },
        .{ .key = 42, .velocity = 74, .grids = &.{"8686868686868686"}, .shape = .drift, .depth = 48, .period = 2, .chance = 100 },
        .{ .key = 46, .velocity = 84, .grids = &.{"..7...........8."}, .shape = .wave, .depth = 48, .period = 2, .chance = 92 },
        .{ .key = 37, .velocity = 72, .grids = &.{"...6...7...5...7"}, .shape = .rise, .depth = 48, .period = 2, .chance = 82 },
        .{ .key = 45, .velocity = 87, .grids = &.{".........7...6.6"}, .shape = .drift, .depth = 48, .period = 2, .chance = 68 },
        .{ .key = 51, .velocity = 69, .grids = &.{"8.....7.8.....7."}, .shape = .wave, .depth = 48, .period = 2, .chance = 85 },
    } },
    .{ .name = "Hardgroove", .note = "Rolling toms", .rolls = 14, .ghosts = 19, .lines = .{
        .{ .key = 36, .velocity = 121, .grids = &four },
        .{ .key = 38, .velocity = 93, .grids = &.{ "...5...7..5....7", ".5....7....5..7." }, .shape = .morph, .depth = 52, .period = 1 },
        .{ .key = 39, .velocity = 100, .grids = &backbeat },
        .{ .key = 42, .velocity = 75, .grids = &.{ "86.586.786.586.7", "7.567.567.567.56" }, .shape = .drift, .depth = 20 },
        .{ .key = 46, .velocity = 94, .grids = &offbeat },
        .{ .key = 48, .velocity = 89, .grids = &.{ "...8..7....8.7..", ".7....8..7....8." }, .shape = .morph, .depth = 56, .period = 1 },
        .{ .key = 45, .velocity = 98, .grids = &.{ ".7...8..7..6..8.", "..8..7..8.7....8" }, .shape = .wave, .depth = 22 },
        .{ .key = 51, .velocity = 77, .grids = &.{ "8.6.8.6.8.6.8.6.", "..8...8...8...8." }, .shape = .rise, .depth = 95, .period = 3 },
    } },
    .{ .name = "Electrofunk", .note = "Snare and rim", .rolls = 13, .ghosts = 12, .lines = .{
        .{ .key = 36, .velocity = 118, .grids = &.{ "9..8..7...9..7..", "9.....89..8....7", "9..7...8.7.8..7." } },
        .{ .key = 38, .velocity = 110, .grids = &backbeat },
        .{ .key = 39, .velocity = 92, .grids = &.{ "....8.......8...", "....8.......8..5" }, .shape = .fall, .depth = 24 },
        .{ .key = 42, .velocity = 79, .grids = &.{ "8.768.7.8.768.7.", "8676..768676..76" }, .shape = .morph, .depth = 58, .period = 1 },
        .{ .key = 46, .velocity = 84, .grids = &.{ ".......8......8.", "..8........8...." }, .shape = .wave, .depth = 40 },
        .{ .key = 37, .velocity = 87, .grids = &.{ ".7...8..7....8..", "...8..7..7.8..7." }, .shape = .drift, .depth = 38 },
        .{ .key = 43, .velocity = 95, .grids = &.{ "..........7..7.8", "......7.8.....7." }, .chance = 79, .shape = .rise, .depth = 62 },
        .{ .key = 51, .velocity = 66, .grids = &.{ "8.....7...8.....", "..7...7...7...7." }, .chance = 71, .shape = .wave, .depth = 66 },
    } },
    .{ .name = "Italo Disco", .note = "Straight 16ths", .rolls = 3, .ghosts = 4, .lines = .{
        .{ .key = 36, .velocity = 116, .grids = &four },
        .{ .key = 38, .velocity = 105, .grids = &backbeat },
        .{ .key = 39, .velocity = 95, .grids = &.{ "....9.......9...", "............9..." }, .shape = .rise, .depth = 32 },
        .{ .key = 42, .velocity = 78, .grids = &.{ "86.686.686.686.6", "87..87.687..87.6" }, .shape = .morph, .depth = 66 },
        .{ .key = 46, .velocity = 93, .grids = &offbeat },
        .{ .key = 37, .velocity = 73, .grids = &.{ "...7...7...7...7", ".7...7...7...7.." }, .shape = .wave, .depth = 48 },
        .{ .key = 47, .velocity = 92, .grids = &.{ "..............78", ".......7...7..8." }, .shape = .rise, .depth = 92 },
        .{ .key = 51, .velocity = 64, .grids = &.{ "7...7...7...7...", "8.......8......." }, .chance = 82, .shape = .drift, .depth = 51, .period = 3 },
    } },
    .{ .name = "Pocket Funk", .note = "Quiet snare taps", .rolls = 4, .ghosts = 52, .lines = .{
        .{ .key = 36, .velocity = 114, .grids = &.{ "9.....8....7.8..", "9..7...89.....7.", "9.....8..7....8." } },
        .{ .key = 38, .velocity = 109, .grids = &.{ ".5..9..5.5..9...", "...59....5..9..5", "....9.5....59..." } },
        .{ .key = 39, .velocity = 71, .grids = &.{ "............7...", "....7..........." }, .chance = 69, .shape = .drift, .depth = 65 },
        .{ .key = 42, .velocity = 72, .grids = &.{ "8.658.7.8.658.7.", "857.8.75857.8.75" }, .shape = .morph, .depth = 65, .period = 1 },
        .{ .key = 46, .velocity = 82, .grids = &.{ "......8.........", ".............8.." }, .shape = .wave, .depth = 41 },
        .{ .key = 37, .velocity = 69, .grids = &.{ "...7......7.....", ".....7.....7...." }, .chance = 81, .shape = .drift, .depth = 44 },
        .{ .key = 45, .velocity = 88, .grids = &.{ ".......7......6.", "..........7....7" }, .shape = .rise, .depth = 84 },
        .{ .key = 51, .velocity = 60, .grids = &.{ "8.......7.......", "..7.......7....." }, .chance = 69, .shape = .wave, .depth = 66 },
    } },
    .{ .name = "Ghettotech", .note = "Deep kick doubles", .rolls = 23, .ghosts = 10, .fills = 2, .lines = .{
        .{ .key = 36, .velocity = 124, .grids = &.{ "9..79...9..79...", "9...9..89...9.7.", "9..8..8.9..8..87", "9...9.7.9..89..7" } },
        .{ .key = 38, .velocity = 102, .grids = &.{ "....8..5....8..7", "....8.......8.67", "....8..7....8..." }, .shape = .morph, .depth = 55, .period = 1 },
        .{ .key = 39, .velocity = 115, .grids = &.{ "....9.......9...", "....9.......9..6" } },
        .{ .key = 42, .velocity = 80, .grids = &.{ "8.768.768.768676", "86.78.7.86.78.76", "8.7.8.768.7.8.76" }, .shape = .morph, .depth = 54, .period = 1 },
        .{ .key = 46, .velocity = 98, .grids = &.{ "..8...8...8...8.", "......8.......8." }, .shape = .wave, .depth = 23 },
        .{ .key = 37, .velocity = 88, .grids = &.{ "...8..7....8..7.", "..7..8....7..8.." }, .shape = .drift, .depth = 47 },
        .{ .key = 43, .velocity = 97, .grids = &.{ ".......8.....7.8", ".....78....8...." }, .shape = .rise, .depth = 78, .period = 1 },
        .{ .key = 51, .velocity = 69, .grids = &.{ "8...7...8...7...", "..7...7...7...7." }, .chance = 83, .shape = .rise, .depth = 92, .period = 3 },
    } },
    .{ .name = "Hypnotic", .note = "Five against four", .rolls = 7, .ghosts = 7, .fills = 4, .lines = .{
        .{ .key = 36, .velocity = 119, .grids = &four },
        .{ .key = 38, .velocity = 72, .grids = &.{ ".......6....7...", "....7......6...." }, .shape = .wave, .depth = 64 },
        .{ .key = 39, .velocity = 89, .grids = &.{ "............8...", "....7.......8..." }, .chance = 80, .shape = .rise, .depth = 82, .period = 3 },
        .{ .key = 42, .velocity = 70, .grids = &.{ "7.6.7.6.7.6.7.6.", "76.576.576.576.5" }, .shape = .morph, .depth = 55 },
        .{ .key = 46, .velocity = 85, .grids = &.{ "..8.......8.....", "......8.......8." }, .shape = .drift, .depth = 38 },
        .{ .key = 37, .velocity = 81, .grids = &.{ "..8..", ".8..6" }, .length = 5, .shape = .wave, .depth = 26, .period = 3 },
        .{ .key = 45, .velocity = 88, .grids = &.{ "...8..7..8..", ".7...8....7." }, .length = 12, .shape = .morph, .depth = 48 },
        .{ .key = 51, .velocity = 62, .grids = &.{ "8...7...8...7...", "..7...7...7...7." }, .shape = .rise, .depth = 100, .period = 4 },
    } },
    .{ .name = "Miami Bass", .note = "Snare plus clap", .rolls = 18, .ghosts = 8, .lines = .{
        .{ .key = 36, .velocity = 125, .grids = &.{ "9.....8...9.....", "9......8..9...7.", "9..7..8......9.." } },
        .{ .key = 38, .velocity = 111, .grids = &backbeat },
        .{ .key = 39, .velocity = 106, .grids = &.{ "....9.......9...", "....9.......9..6" } },
        .{ .key = 42, .velocity = 74, .grids = &.{ "8.7.8.768.7.8.76", "8.768.7.8.768.76" }, .shape = .morph, .depth = 55, .period = 1 },
        .{ .key = 46, .velocity = 91, .grids = &.{ "......8.......8.", "...8.......8...." }, .shape = .fall, .depth = 32 },
        .{ .key = 37, .velocity = 90, .grids = &.{ "....7...6...7...", "....7..6....7..." }, .shape = .drift, .depth = 30 },
        .{ .key = 41, .velocity = 96, .grids = &.{ ".........7.8..7.", "..7....8.......7" }, .shape = .wave, .depth = 63 },
        .{ .key = 51, .velocity = 65, .grids = &.{ "8.........8.....", "8.....7........." }, .chance = 78, .shape = .rise, .depth = 75 },
    } },
    .{ .name = "Nu Disco", .note = "Two or four kicks", .rolls = 6, .ghosts = 17, .lines = .{
        .{ .key = 36, .velocity = 114, .grids = &.{ "9.......9.....5.", "9...8...9...8...", "9.......9..6...." } },
        .{ .key = 38, .velocity = 106, .grids = &backbeat },
        .{ .key = 39, .velocity = 90, .grids = &.{ "....7.......8...", "............8..5" }, .shape = .rise, .depth = 38 },
        .{ .key = 42, .velocity = 71, .grids = &.{ "86.58..786.58..7", "8.768.758.768.75" }, .shape = .drift, .depth = 29 },
        .{ .key = 46, .velocity = 89, .grids = &offbeat, .shape = .wave, .depth = 16 },
        .{ .key = 37, .velocity = 74, .grids = &.{ "...7..8....7..8.", ".7...7...7...7.." }, .shape = .morph, .depth = 58 },
        .{ .key = 47, .velocity = 83, .grids = &.{ ".......7.....7.8", "...7......8....7" }, .chance = 74, .shape = .rise, .depth = 78 },
        .{ .key = 51, .velocity = 68, .grids = &.{ "8...7...8...7...", "8..7..7.8..7..7." }, .shape = .wave, .depth = 68, .period = 3 },
    } },
    .{ .name = "Slap Funk", .note = "Snare pickup", .rolls = 8, .ghosts = 32, .lines = .{
        .{ .key = 36, .velocity = 117, .grids = &.{ "9....7.89....7..", "9..7..8.9..7..8.", "9.7....89.7....8" } },
        .{ .key = 38, .velocity = 112, .grids = &.{ "...59..5...59...", "....9..5..59...5", ".5..9....5..9.5." } },
        .{ .key = 39, .velocity = 84, .grids = &.{ "....8...........", "............8..." }, .shape = .wave, .depth = 62 },
        .{ .key = 42, .velocity = 77, .grids = &.{ "85678.7585678.75", "8.75867.8.758676" }, .shape = .morph, .depth = 55, .period = 1 },
        .{ .key = 46, .velocity = 93, .grids = &.{ "...8.......8....", ".......8......8." }, .shape = .drift, .depth = 34 },
        .{ .key = 37, .velocity = 71, .grids = &.{ ".7...7...7...7..", "..7....8..7..8.." }, .chance = 81, .shape = .wave, .depth = 47 },
        .{ .key = 45, .velocity = 94, .grids = &.{ ".......7......78", ".....7....7....8" }, .shape = .rise, .depth = 87 },
        .{ .key = 51, .velocity = 70, .grids = &.{ "8.......8.....7.", "8...7...8...7..." }, .shape = .drift, .depth = 63 },
    } },
    .{ .name = "Jit Breaks", .note = "Two bar cuts", .rolls = 27, .ghosts = 8, .fills = 2, .lines = .{
        .{ .key = 36, .velocity = 123, .grids = &.{ "9..8.7....9.....9..8.7....98..87", "9.87.....78..8..9.87.....78....8", "9..8..8......87.9..8..8.9..8..87" }, .length = 32 },
        .{ .key = 38, .velocity = 109, .grids = &.{ "....9.......9..7", "....9..7....9.67", "....9......79..." } },
        .{ .key = 39, .velocity = 112, .grids = &.{ "....9.......9...", "....9.......9..7" } },
        .{ .key = 42, .velocity = 81, .grids = &.{ "8676....8.768.76", "8.768.76....8676", "8.7.8676..7.8.76" }, .shape = .morph, .depth = 51, .period = 1 },
        .{ .key = 46, .velocity = 95, .grids = &.{ "......8......8..", "..8.......8....8" }, .shape = .wave, .depth = 31 },
        .{ .key = 37, .velocity = 87, .grids = &.{ "...8.7.....8.7..", "..7...8..7....8." }, .shape = .drift, .depth = 48 },
        .{ .key = 43, .velocity = 100, .grids = &.{ "......78.....78.", "...7......87...8" }, .shape = .morph, .depth = 65, .period = 1 },
        .{ .key = 51, .velocity = 69, .grids = &.{ "8.....7...8.....", "8..7..7.8....7.." }, .shape = .rise, .depth = 92, .period = 3 },
    } },
};
comptime {
    @setEvalBranchQuota(40_000);
    for (presets[1..]) |p| for (p.lines) |l| {
        std.debug.assert(p.note.len <= 17);
        std.debug.assert(l.key >= 36 and l.key <= 51 and l.grids.len > 0);
        for (l.grids) |g| std.debug.assert(g.len == (if (l.length == 0) 16 else l.length));
    };
}

/// Put a preset on the lane, with its mix in the host controls.
pub fn load(k: *Kit, s: *music.Settings, index: u8) void {
    k.* = .{ .preset = index };
    s.drum = (music.Settings{}).drum;
    if (index == 0) return;
    const p = &presets[index];
    k.fills = p.fills;
    s.drum[@backingInt(Mod.rolls)] = p.rolls;
    s.drum[@backingInt(Mod.ghosts)] = p.ghosts;
    for (&k.voices, &p.lines, 0..) |*v, l, i| {
        v.* = .{ .key = l.key, .shape = l.shape, .depth = l.depth, .period = l.period, .length = l.length };
        s.drum[first_amount + i] = l.amount;
        s.drum[first_chance + i] = l.chance;
    }
}

/// The instrument that plays a key, or the closest one there is.
pub fn nearest(k: *const Kit, key: u7) usize {
    for (k.voices, 0..) |v, i| if (v.key == key) return i;
    return switch (key) {
        35, 36 => kick,
        37...40 => snare,
        42, 44 => closed,
        46 => open,
        else => perc1,
    };
}
/// Ready for steps that say everything themselves: full chance, no curve,
/// one length for all.
pub fn settle(k: *Kit, s: *music.Settings) void {
    if (s.drums == 0) s.drums = 55;
    for (&s.drum, (music.Settings{}).drum, 0..) |*v, default, i| {
        if (i < first_amount) v.* = if (i == @backingInt(Mod.chance)) 100 else 0 else if (i >= first_chance) v.* = 100 else if (v.* == 0) v.* = default;
    }
    for (&k.voices) |*v| v.* = .{ .key = v.key, .mute = v.mute, .solo = v.solo };
}

/// What the pattern around the kit contributes.
pub const Place = struct { s: music.Settings, density: u7, len: u8, rotate: u6 = 0, sparse: bool = false, alternate: u2 = 0 };
pub const Hit = struct { voice: u8, key: u7, velocity: u7, repeats: u2 = 0 };
pub const Odds = struct {
    chance: u8, // percent, at this point of the curve
    velocity: u7,
    repeats: u2 = 0,
    ghost: bool = false, // not part of the groove itself
};

pub fn position(k: *const Kit, p: Place, voice: usize, index: i64) u8 {
    const v = k.voices[voice];
    return @intCast(@mod(index - p.rotate - v.rotate, v.span(p)));
}

fn dice(seed: u16, salt: u16, index: i64) u32 {
    return music.random(seed ^ salt *% 0x9e37, @truncate(@as(u64, @bitCast(index))));
}
fn percent(a: u32, b: u32) u32 {
    return (a * b + 50) / 100;
}

/// The curve from 0 to 100. At 100 the instrument has its full chance.
pub fn curve(v: Voice, seed: u16, voice: usize, index: i64) u8 {
    const period = @as(i64, 16) << v.period;
    const phase = @as(f32, @floatFromInt(@mod(index, period))) / @as(f32, @floatFromInt(period));
    const level: f32 = switch (v.shape) {
        .steady, .morph => 1,
        .rise => @min(1, phase * 16 / 15),
        .fall => 1 - @min(1, phase * 16 / 15),
        .wave => smooth(@abs(1 - 2 * phase)),
        .drift => blk: {
            const n = @divFloor(index, period);
            var ends: [2]f32 = undefined;
            for (&ends, 0..) |*e, i| e.* = @floatFromInt(dice(seed, @intCast(300 + voice), n + @as(i64, @intCast(i))) % 101);
            break :blk std.math.lerp(ends[0], ends[1], smooth(phase)) / 100;
        },
    };
    return @intFromFloat(@round(level * 100));
}
fn smooth(t: f32) f32 {
    return t * t * (3 - 2 * t);
}
fn depth(k: *const Kit, s: music.Settings, voice: usize) u32 {
    return percent(k.voices[voice].depth, s.drum[@backingInt(Mod.evolve)]);
}

/// The seed whose groove this step follows. Vary and a morphing curve
/// replace some steps with another take. The first period is the groove.
fn take(k: *const Kit, s: music.Settings, voice: usize, pos: u8, index: i64) u16 {
    const salt: u32 = @intCast(voice * 64 + pos);
    if (k.voices[voice].shape == .morph) {
        const n = @divFloor(index, @as(i64, 16) << k.voices[voice].period);
        const now: u16 = @truncate(dice(s.seed, 77, n));
        if (n != 0 and music.random(now, 40_000 + salt) % 100 < depth(k, s, voice)) return now;
    }
    if (k.amount != 0 and music.random(k.variation, 41_000 + salt) % 100 < k.amount) return @truncate(music.random(s.seed ^ k.variation, 42_000));
    return s.seed;
}

/// The chance that an instrument plays at a step, or null for never.
/// Apply accents before density and chance, leaving explicit edits intact.
pub fn alternateMark(alt: u2, voice: usize, pos: usize, mark: u8) ?u8 {
    return switch (alt) {
        0 => mark,
        1 => if (voice <= clap or voice == closed and pos % 4 == 2) mark else null,
        2 => if (voice == closed) "8..68..78..68..7"[pos % 16] else if (voice == perc1) ".....7.....7..7."[pos % 16] else mark,
        3 => if (voice == closed) "8675867586758675"[pos % 16] else if (voice == snare and pos % 8 == 7 and mark == '.') '6' else mark,
    };
}

pub fn odds(k: *const Kit, p: Place, voice: usize, index: i64) ?Odds {
    const s = p.s;
    const amount = s.drum[first_amount + voice];
    if (p.density == 0 or amount == 0 or s.bypass) return null;
    const v = k.voices[voice];
    const line = presets[k.preset].lines[voice];
    const pos = k.position(p, voice, index);
    const local = index - p.rotate;
    const step = k.steps[voice][pos];
    const full = percent(s.drum[@backingInt(Mod.chance)], s.drum[first_chance + voice]);
    const deep = k.depth(s, voice);
    const high: u32 = curve(v, s.seed, voice, local);
    // The groove thins towards the low point of the curve.
    const chance = percent(full, 100 - percent(deep, 100 - high));
    if (step.set) {
        if (!step.on) return null;
        // Count passes from the transport. Rotating a hit across the downbeat
        // moves its position without changing which pass it belongs to.
        if (step.cycle != 0 and @mod(@divFloor(index, v.span(p)), @as(i64, step.cycle) + 1) != step.pass) return null;
        return .{ .chance = @intCast(percent(chance, @as(u32, step.chance) * 10)), .velocity = scale(step.velocity, v.level), .repeats = step.repeats };
    }
    if (p.sparse and voice <= clap) return null;
    if (v.pulses != 0) {
        const velocity: i32 = switch (v.pulse(p, pos)) {
            .rest => return null,
            .hit => @as(i32, line.velocity) - if (v.accents > 0) @as(i32, 16) else 0,
            .accent => @as(i32, line.velocity) + 14,
        };
        return .{ .chance = @intCast(chance), .velocity = scale(velocity, v.level) };
    }

    const seed = k.take(s, voice, pos, local);
    const grid = line.grids[music.random(seed, 50_000 + @as(u32, @intCast(voice))) % line.grids.len];
    const mark = alternateMark(p.alternate, voice, pos, grid[pos % grid.len]) orelse return null;
    const weight: i32 = if (mark == '.') 0 else mark - '0';
    var threshold = 100 - 11 * weight;
    if (weight > 0 and weight < 8) threshold += @as(i32, @intCast(music.random(seed, 51_000 + @as(u32, @intCast(voice * 64)) + pos) % 15)) - 7;
    const reach: i32 = @intCast(@min(100, @as(u32, p.density) * amount / 50));
    var velocity: i32 = line.velocity;
    if (weight < 6 and voice <= clap) velocity -= 24;
    if (voice >= closed and pos % 4 != 0) velocity -= if (pos % 2 == 0) 4 else 12;
    if (weight > 0 and reach >= threshold) return .{ .chance = @intCast(chance), .velocity = scale(velocity, v.level) };

    // Steps just outside the groove join in near the top of the curve.
    var extra: u32 = 0;
    const gap = threshold - reach;
    if (weight > 0 and gap < 30 and v.shape != .steady and v.shape != .morph)
        extra = percent(percent(full, percent(deep, high)), @intCast(@divTrunc((30 - gap) * 5, 2)));
    const ghosts = s.drum[@backingInt(Mod.ghosts)];
    if (voice == snare or voice == closed or voice == perc1 or voice == perc2) {
        // Odd sixteenths sit between the beats, where ghosts belong.
        extra = @max(extra, percent(percent(full, ghosts), if (pos % 2 == 1) 45 else if (pos % 4 == 2) 18 else 0));
    }
    if (extra == 0) return null;
    return .{ .chance = @intCast(extra), .velocity = scale(@divTrunc(velocity * 55, 100), v.level), .ghost = true };
}
fn scale(velocity: i32, level: u7) u7 {
    return @intCast(std.math.clamp(@divTrunc(velocity * level + 50, 100), 1, 127));
}

/// Four ways to turn a loop around on its last beat.
fn fill(k: *const Kit, p: Place, voice: usize, index: i64) ?union(enum) { rest, hit: Odds } {
    if (k.fills == 0 or p.sparse or p.len < 16 or p.s.bypass) return null;
    const local = index - p.rotate;
    const beat = @mod(local, p.len) - (p.len - 4);
    if (beat < 0) return null;
    const loop = @divFloor(local, p.len);
    const every = @as(i64, 1) << @intCast(k.fills - 1);
    if (@mod(loop + 1, every) != 0) return null;
    const level = k.voices[voice].level;
    const rising = 64 + 15 * @as(i32, @intCast(beat));
    switch (dice(p.s.seed, 91, loop) % 4) {
        0 => {
            if (voice == kick and beat > 0) return .rest;
            if (voice == snare) return .{ .hit = .{ .chance = 100, .velocity = scale(rising, level), .repeats = if (beat == 3) 1 else 0 } };
        },
        1 => {
            if (voice == perc2 and beat < 2 or voice == perc1 and beat >= 2) return .{ .hit = .{ .chance = 100, .velocity = scale(rising + 10, level) } };
        },
        2 => {
            if (voice == kick and beat >= 2) return .{ .hit = .{ .chance = 100, .velocity = scale(rising, level) } };
            if (voice == open and beat == 2) return .{ .hit = .{ .chance = 100, .velocity = scale(92, level) } };
        },
        else => {
            if (voice <= snare and beat == 2) return .rest;
            if (voice == clap and beat == 3) return .{ .hit = .{ .chance = 100, .velocity = scale(96, level), .repeats = 2 } };
        },
    }
    return null;
}

fn soloed(k: *const Kit) bool {
    for (k.voices) |v| if (v.solo) return true;
    return false;
}
pub fn audible(k: *const Kit, voice: usize) bool {
    return !k.voices[voice].mute and (k.voices[voice].solo or !k.soloed());
}

/// Whether one instrument sounds at a step, once every die has been cast.
pub fn play(k: *const Kit, p: Place, voice: usize, index: i64) ?Hit {
    const s = p.s;
    if (p.density == 0 or s.drum[first_amount + voice] == 0) return null;
    const pos = k.position(p, voice, index);
    const own = k.steps[voice][pos].set;
    var chosen = k.odds(p, voice, index);
    if (!own and k.voices[voice].pulses == 0) if (k.fill(p, voice, index)) |f| switch (f) {
        .rest => return null,
        .hit => |o| chosen = .{ .chance = @intCast(percent(s.drum[@backingInt(Mod.chance)], s.drum[first_chance + voice])), .velocity = o.velocity, .repeats = o.repeats },
    };
    const o = chosen orelse return null;
    if (o.chance < 100 and dice(s.seed, @intCast(500 + voice), index) % 100 >= o.chance) return null;
    var hit = Hit{ .voice = @intCast(voice), .key = k.voices[voice].key, .velocity = o.velocity, .repeats = o.repeats };
    const r = dice(s.seed, @intCast(600 + voice), index);
    if (!own) {
        // A little human movement, different in every bar.
        hit.velocity = @intCast(std.math.clamp(@as(i32, hit.velocity) + @as(i32, @intCast(r % 11)) - 5, 1, 127));
        const eligible = voice == snare or voice == closed or voice == perc1 or voice == perc2;
        if (eligible and !o.ghost and hit.repeats == 0 and pos % 4 != 0 and (r >> 8) % 100 < percent(s.drum[@backingInt(Mod.rolls)], if (voice == snare) 20 else 50))
            hit.repeats = ([_]u2{ 1, 1, 2, 3 })[(r >> 16) % 4];
    }
    return hit;
}

/// A closed hat gives way to an open one.
pub fn hidden(k: *const Kit, p: Place, voice: usize, index: i64) bool {
    return voice == closed and k.audible(open) and k.play(p, open, index) != null;
}

/// Everything that sounds at a step. Two instruments on the same key play once.
pub fn hits(k: *const Kit, p: Place, index: i64, out: *[count]Hit) []const Hit {
    var n: usize = 0;
    for (0..count) |voice| {
        if (!k.audible(voice) or k.hidden(p, voice, index)) continue;
        const h = k.play(p, voice, index) orelse continue;
        const twin = for (out[0..n]) |*o| {
            if (o.key == h.key) break o;
        } else null;
        if (twin) |o| {
            if (h.velocity > o.velocity) o.velocity = h.velocity;
            continue;
        }
        out[n] = h;
        n += 1;
    }
    return out[0..n];
}

pub const Edit = union(enum) {
    preset: u8,
    fills: i8,
    /// Another take for this percentage of the steps.
    vary: u8,
    step: struct { voice: u3, pos: u8, property: enum { toggle, velocity, chance, repeats, pass, cycle, reset, on, off, set_velocity, set_chance, set_repeats }, delta: i16 = 0 },
    voice: struct { voice: u3, property: enum { mute, solo, key, level, length, rotate, pulses, accents, shape, depth, period, reset }, delta: i16 = 0 },
};

pub fn vary(k: *Kit, seed: u16, amount: u8) void {
    k.variation = seed;
    k.amount = @min(amount, 100);
}
fn wrap(v: anytype, delta: i16, n: i16) @TypeOf(v) {
    return @intCast(@mod(@as(i16, v) + delta, n));
}

/// Edits that only change the pattern. A preset also changes the settings.
pub fn edit(k: *Kit, p: Place, e: Edit) void {
    switch (e) {
        .preset => unreachable,
        .fills => |d| k.fills = wrap(k.fills, d, fill_names.len),
        .vary => unreachable,
        .step => |t| {
            const step = &k.steps[t.voice][t.pos];
            const line = presets[k.preset].lines[t.voice];
            // The groove at this step, as the first loop would hear it.
            var bare = k.*;
            bare.steps[t.voice][t.pos] = .{};
            const at = @as(i64, t.pos) + p.rotate + k.voices[t.voice].rotate;
            const natural = bare.odds(p, t.voice, at);
            const sounding = if (step.set) step.on else natural != null and !natural.?.ghost;
            if (t.property == .reset) {
                step.* = .{};
                return;
            }
            var next = step.*;
            if (!next.set) next = .{ .set = true, .on = sounding, .velocity = if (natural) |n| (if (n.ghost) line.velocity else n.velocity) else line.velocity };
            switch (t.property) {
                .toggle => {
                    next.on = !sounding;
                    // Back to what the groove does anyway.
                    if (step.set and (natural != null and !natural.?.ghost) == next.on and next.chance == 10 and next.repeats == 0 and next.cycle == 0) next = .{};
                },
                .cycle => {
                    next.cycle = wrap(next.cycle, t.delta, 8);
                    next.pass = @min(next.pass, next.cycle);
                },
                .pass => {
                    if (next.cycle == 0) next.cycle = 1;
                    next.pass = wrap(next.pass, t.delta, @as(i16, next.cycle) + 1);
                },
                .velocity => next.velocity = @intCast(std.math.clamp(@as(i16, next.velocity) + t.delta, 1, 127)),
                .chance => next.chance = @intCast(std.math.clamp(@as(i16, next.chance) + t.delta, 0, 10)),
                .repeats => next.repeats = @intCast(std.math.clamp(@as(i16, next.repeats) + t.delta, 0, 3)),
                .reset => unreachable,
                .on, .off => {
                    if (sounding == (t.property == .on)) return;
                    next.on = !sounding;
                },
                // A gesture that draws values says where they end up.
                .set_velocity => next.velocity = @intCast(std.math.clamp(t.delta, 1, 127)),
                .set_chance => next.chance = @intCast(std.math.clamp(t.delta, 0, 10)),
                .set_repeats => next.repeats = @intCast(std.math.clamp(t.delta, 0, 3)),
            }
            step.* = next;
        },
        .voice => |t| {
            const v = &k.voices[t.voice];
            switch (t.property) {
                .mute => v.mute = !v.mute,
                .solo => v.solo = !v.solo,
                .key => v.key = @intCast(std.math.clamp(@as(i16, v.key) + t.delta, 0, 127)),
                .level => v.level = @intCast(std.math.clamp(@as(i16, v.level) + t.delta, 5, 127)),
                .length => {
                    const now: i16 = if (v.length == 0) p.len else v.length;
                    const next = @mod(now + t.delta - 1, 64) + 1;
                    v.length = if (next == p.len) 0 else @intCast(next);
                    v.rotate = @intCast(@mod(v.rotate, next));
                    v.pulses = @min(v.pulses, v.span(p));
                    v.accents = @min(v.accents, v.pulses);
                },
                .pulses => {
                    v.pulses = wrap(@min(v.pulses, v.span(p)), t.delta, @as(i16, v.span(p)) + 1);
                    v.accents = @min(v.accents, v.pulses);
                },
                .accents => v.accents = wrap(@min(v.accents, v.span(p)), t.delta, @as(i16, @min(v.pulses, v.span(p))) + 1),
                .rotate => v.rotate = wrap(v.rotate, t.delta, if (v.length == 0) p.len else v.length),
                .shape => v.shape = @fromBackingInt(wrap(@as(u3, @backingInt(v.shape)), t.delta, @typeInfo(Shape).@"enum".field_names.len)),
                .depth => v.depth = @intCast(std.math.clamp(@as(i16, v.depth) + t.delta, 0, 100)),
                .period => v.period = @intCast(std.math.clamp(@as(i16, v.period) + t.delta, 0, periods - 1)),
                .reset => k.steps[t.voice] = @splat(.{}),
            }
        },
    }
}

pub const legacy_size = 8 + count * 8 + count * 64 * 2;
pub const size = legacy_size + count * 64;

pub fn needsCycles(k: *const Kit) bool {
    if (!k.active()) return false;
    for (&k.voices) |v| if (v.pulses != 0) return true;
    for (&k.steps) |*row| for (row) |step| if (step.cycle != 0) return true;
    return false;
}

pub fn encode(k: *const Kit, bytes: []u8) void {
    const extended = bytes.len == size;
    std.debug.assert(extended or (bytes.len == legacy_size and !k.needsCycles()));
    bytes[0..8].* = .{ k.preset, k.fills, k.amount, 0, @truncate(k.variation), @truncate(k.variation >> 8), 0, 0 };
    var off: usize = 8;
    for (k.voices) |v| {
        std.mem.writeInt(u64, bytes[off..][0..8], @bitCast(v), .little);
        off += 8;
    }
    for (&k.steps) |*row| for (row) |step| {
        const word: u24 = @bitCast(step);
        std.mem.writeInt(u16, bytes[off..][0..2], @truncate(word), .little);
        off += 2;
        if (extended) {
            bytes[off] = @intCast(word >> 16);
            off += 1;
        }
    };
}
pub fn decode(bytes: []const u8) ?Kit {
    const extended = bytes.len == size;
    if (!extended and bytes.len != legacy_size) return null;
    if (bytes[0] >= presets.len or bytes[1] >= fill_names.len or bytes[2] > 100 or bytes[3] != 0 or bytes[6] != 0 or bytes[7] != 0) return null;
    var k = Kit{ .preset = bytes[0], .fills = bytes[1], .amount = bytes[2], .variation = std.mem.readInt(u16, bytes[4..6], .little) };
    var off: usize = 8;
    for (&k.voices) |*v| {
        const raw = std.mem.readInt(u64, bytes[off..][0..8], .little);
        // Check the shape before it becomes an enum.
        if (raw >> 29 & 7 >= @typeInfo(Shape).@"enum".field_names.len) return null;
        v.* = @bitCast(raw);
        if (!v.valid() or ((!extended or !k.active()) and v.pulses != 0)) return null;
        off += 8;
    }
    for (&k.steps) |*row| for (row) |*step| {
        var word: u24 = std.mem.readInt(u16, bytes[off..][0..2], .little);
        off += 2;
        if (extended) {
            word |= @as(u24, bytes[off]) << 16;
            off += 1;
        }
        step.* = @bitCast(word);
        if (!step.valid() or (!k.active() and step.cycle != 0)) return null;
    };
    return k;
}

const testing = std.testing;
fn each(index: u8, seed: u16) struct { Kit, Place } {
    var s = music.Settings{ .seed = seed };
    var k = Kit{};
    k.load(&s, index);
    return .{ k, .{ .s = s, .density = 55, .len = 32 } };
}

test "every preset layers several instruments and changes as it repeats" {
    var out: [count]Hit = undefined;
    for (1..presets.len) |index| for (0..20) |seed| {
        const k, const p = each(@intCast(index), @intCast(seed * 911 + 5));
        var heard: u8 = 0;
        var loops: [16]u64 = @splat(0);
        for (0..16 * 32) |i| {
            const list = k.hits(p, @intCast(i), &out);
            for (list, 0..) |h, a| {
                heard |= @as(u8, 1) << @intCast(h.voice);
                loops[i / 32] = loops[i / 32] *% 31 +% (i % 32 * 8 + h.voice);
                for (list[a + 1 ..]) |other| try testing.expect(other.key != h.key);
            }
        }
        try testing.expect(@popCount(heard) >= 6);
        var different: usize = 0;
        for (loops[1..]) |l| different += @intFromBool(l != loops[0]);
        try testing.expect(different >= 12);
        // Dust varies its anchor. One Drop leaves beat one empty.
        const name = presets[index].name;
        if (std.mem.eql(u8, name, "One Drop")) {
            try testing.expect(k.play(p, kick, 0) == null and k.play(p, kick, 8) != null);
        } else if (!std.mem.eql(u8, name, "Dust")) for (0..8) |loop| try testing.expect(k.play(p, kick, @intCast(loop * 32)) != null);
    };
}

test "chance follows its curve, and the host controls reach every instrument" {
    const expect = testing.expect;
    var k, var p = each(1, 7);
    k.fills = 0;
    k.voices[closed] = .{ .key = 42, .shape = .rise, .depth = 100, .period = 2 };
    p.s.drum[first_chance + closed] = 100;
    // Four bars: silent at the start, certain at the end.
    try testing.expectEqual(0, k.odds(p, closed, 0).?.chance);
    var last: u8 = 0;
    for (0..64) |i| if (k.odds(p, closed, @intCast(i))) |o| if (!o.ghost) {
        try expect(o.chance >= last);
        last = o.chance;
    };
    try testing.expectEqual(100, last);
    try testing.expectEqual(0, k.odds(p, closed, 64).?.chance);
    // No evolution leaves the plain chance.
    p.s.drum[@backingInt(Mod.evolve)] = 0;
    try testing.expectEqual(100, k.odds(p, closed, 0).?.chance);
    p.s.drum[@backingInt(Mod.chance)] = 50;
    p.s.drum[first_chance + closed] = 50;
    try testing.expectEqual(25, k.odds(p, closed, 0).?.chance);
    p.s.drum[first_amount + closed] = 0;
    for (0..64) |i| try expect(k.play(p, closed, @intCast(i)) == null);
    // Everything stays in range for any position, also before zero.
    for (std.enums.values(Shape)) |shape| for (0..periods) |period| for (0..600) |i| {
        const at = @as(i64, @intCast(i)) * 7 - 2000;
        try expect(curve(.{ .shape = shape, .period = @intCast(period) }, 9, 3, at) <= 100);
    };
}

test "a step set by hand keeps its place, chance and hits, and resets to the groove" {
    const k0, const p = each(8, 400);
    var k = k0;
    k.fills = 0;
    const t = .{ .voice = 0, .pos = 6 };
    const at = struct {
        fn e(property: anytype, delta: i16) Edit {
            return .{ .step = .{ .voice = t.voice, .pos = t.pos, .property = property, .delta = delta } };
        }
    }.e;
    try testing.expect(k.play(p, 0, 6) == null);
    k.edit(p, at(.toggle, 0));
    k.edit(p, at(.repeats, 2));
    for (0..6) |loop| try testing.expectEqual(2, k.play(p, 0, @intCast(6 + 32 * loop)).?.repeats);
    k.edit(p, at(.chance, -5));
    var n: usize = 0;
    for (0..400) |loop| n += @intFromBool(k.play(p, 0, @intCast(6 + 32 * loop)) != null);
    try testing.expect(n > 160 and n < 240);
    k.edit(p, at(.reset, 0));
    try testing.expectEqual(k0.steps, k.steps);
    // Off and on again leaves no mark.
    const down = Edit{ .step = .{ .voice = 0, .pos = 0, .property = .toggle } };
    k.edit(p, down);
    try testing.expect(k.play(p, 0, 0) == null and k.steps[0][0].set);
    k.edit(p, down);
    try testing.expectEqual(k0.steps, k.steps);
}

test "kits survive encoding and refuse damage" {
    var k, _ = each(17, 3);
    k.vary(812, 35);
    k.steps[3][63] = .{ .set = true, .on = true, .chance = 4, .repeats = 3 };
    k.voices[7].mute = true;
    var bytes: [size]u8 = undefined;
    k.encode(&bytes);
    try testing.expectEqual(k, decode(&bytes).?);
    for ([_]usize{ 0, 1, 2, 3, 6, 11, 15, 73 }) |at| {
        const old = bytes[at];
        bytes[at] = 255;
        try testing.expect(decode(&bytes) == null);
        bytes[at] = old;
    }
}

test "a pulse row has exact hit and accent counts, even around negative seeks" {
    var k, var p = each(1, 117);
    p.rotate = 3;
    k.fills = 1;
    const v = &k.voices[kick];
    v.rotate = 4;
    for ([_]u7{ 1, 5, 12, 16, 31, 64 }) |len| {
        v.length = len;
        for (1..@as(usize, len) + 1) |n| {
            v.pulses = @intCast(n);
            v.accents = @intCast(n / 3);
            var strikes: usize = 0;
            var strong: usize = 0;
            for (0..len) |i| {
                const index = @as(i64, @intCast(i)) - len;
                const position_now = k.position(p, kick, index);
                const pulse = v.pulse(p, position_now);
                const attack = k.play(p, kick, index);
                try testing.expectEqual(pulse != .rest, attack != null);
                try testing.expectEqual(attack != null, k.play(p, kick, index + len) != null);
                strikes += @intFromBool(attack != null);
                strong += @intFromBool(pulse == .accent);
            }
            try testing.expectEqual(n, strikes);
            try testing.expectEqual(n / 3, strong);
        }
    }
}

test "written passes follow each drum's length with independent repeats, rotation and resets" {
    var k, const p = each(1, 77);
    k.voices[kick].length = 5;
    k.voices[kick].rotate = 2;
    k.voices[kick].pulses = 2;
    k.steps[kick][0] = .{ .set = true, .on = true, .cycle = 2, .pass = 1, .repeats = 2 };
    k.steps[kick][1] = .{ .set = true, .on = true, .cycle = 1, .pass = 0 };
    for ([_]i64{ 7, 0, -2, 5, 1, 2, 3, -1, 8 }) |lap| {
        const a = k.play(p, kick, lap * 5 + 2);
        try testing.expectEqual(@mod(lap, 3) == 1, a != null);
        if (a) |h| try testing.expectEqual(2, h.repeats);
        try testing.expectEqual(@mod(lap, 2) == 0, k.play(p, kick, lap * 5 + 3) != null);
    }
    k.edit(p, .{ .step = .{ .voice = kick, .pos = 0, .property = .reset } });
    try testing.expect(k.play(p, kick, 2) != null);
    k.edit(p, .{ .step = .{ .voice = kick, .pos = 0, .property = .off } });
    try testing.expect(k.play(p, kick, 7) == null);
}

test "old kit bytes stay compatible and damaged conditions are refused" {
    var k, _ = each(1, 5);
    var old: [legacy_size]u8 = undefined;
    k.encode(&old);
    try testing.expectEqual(k, decode(&old).?);
    var bytes: [size]u8 = undefined;
    k.voices[0].pulses = 4;
    k.steps[0][0] = .{ .set = true, .on = true, .pass = 7, .cycle = 7 };
    k.encode(&bytes);
    try testing.expectEqual(k, decode(&bytes).?);
    try testing.expect(decode(bytes[0..legacy_size]) == null);
    bytes[8 + count * 8 + 2] = 7;
    try testing.expect(decode(&bytes) == null);
}
