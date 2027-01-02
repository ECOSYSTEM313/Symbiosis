//! Genre grooves behind New Seed and Vary. Every step has a weight from 1 to
//! 9. Density decides how deep into those weights a lane plays, so the beat
//! stays put while ornaments come and go. A seed picks between written lines
//! and nudges the light steps. Nothing here depends on earlier playback.
const std = @import("std");
const music = @import("chrono");
const Pattern = @import("pattern.zig");
const Cell = Pattern.Cell;
const Kit = @import("kit.zig");
const Flavor = @This();

pub const Id = enum(u8) { free, techno, detroit, acid, electro, house, deep, trance, breaks, jungle, hiphop, synthwave, ambient, garage, trap, footwork, minimal, dub, afro, tribal, dembow, disco, funk, reggae, liquid, hardgroove, electrofunk, italo, pocket_funk, ghettotech, hypnotic, miami_bass, nu_disco, slap_funk, jit };
/// The job a pattern has in a song. The notes stay related across parts.
pub const Part = enum(u8) { main, lift, strip, peak };
pub const part_names = [_][]const u8{ "MAIN", "LIFT", "BREAK", "PEAK" };

id: Id = .free,
part: Part = .main,
alts: [4]u2 = @splat(0),

pub const alternate_names = [4][4][]const u8{
    .{ "STYLE", "CLIMB", "REPLY", "SPACE" },
    .{ "STYLE", "OCTAVE", "WALK", "PUSH" },
    .{ "STYLE", "STABS", "PAD", "PUSH" },
    .{ "STYLE", "SPARSE", "SKIP", "BUSY" },
};

const Line = struct { grid: []const u8, tones: []const u8 = "r", gate: u7 = 60 };
const Drum = struct { key: u7, grids: []const []const u8, velocity: u7 = 100 };
const Recipe = struct {
    name: []const u8,
    note: []const u8,
    bpm: u8,
    scales: []const u6,
    swing: u6 = 0,
    length: u3 = 4,
    rate: u2 = 3,
    levels: [4]u7, // melody, bass, chords, drums
    progressions: []const [4]u8,
    voicing: music.Harmony.Voicing = .smooth,
    kit: []const Drum, // kick, backbeat, closed hat, open hat, then percussion
    bass: []const Line,
    chords: []const Line,
    lead: []const Line,
    span: i8 = 5, // widest melodic move away from the chord root
    fills: bool = true,
};

// Scale numbers in composition.catalog.
const major = 0;
const minor = 1;
const dorian = 2;
const phrygian = 3;
const lydian = 4;
const harmonic = 7;
const four = [_][]const u8{ "9...9...9...9...", "9...9...9...9..3", "9...9...9..39...", "9...9..39...9.3." };
const backbeat = [_][]const u8{ "....9.......9...", "....9.......9..3", "....9..3....9..." };

// Use the same source rhythms when a style supplies a simple percussion
// lane, or a user switches off its full eight-instrument kit.
fn fallbackKit(id: Id) [6]Drum {
    const lines = Kit.presets[drumPreset(id)].lines;
    var out: [6]Drum = undefined;
    for (&out, [_]usize{ 0, 1, 3, 4, 5, 6 }) |*d, i| {
        const l = lines[i];
        d.* = .{ .key = l.key, .grids = l.grids, .velocity = l.velocity };
    }
    return out;
}

pub const recipes = blk: {
    @setEvalBranchQuota(100_000);
    var all: [std.enums.values(Id).len]Recipe = undefined;
    all[@backingInt(Id.free)] = .{ .name = "Free", .note = "Plain engine", .bpm = 120, .scales = &.{}, .levels = music.default_levels, .progressions = &.{}, .kit = &.{}, .bass = &.{}, .chords = &.{}, .lead = &.{} };
    all[@backingInt(Id.techno)] = .{
        .name = "Techno",
        .note = "Rolling bass",
        .bpm = 134,
        .scales = &.{ minor, phrygian },
        .swing = 4,
        .levels = .{ 46, 55, 46, 55 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 5, 5 }, .{ 0, 0, 0, 6 }, .{ 0, 5, 0, 6 } },
        .rate = 2,
        .span = 3,
        .kit = &.{
            .{ .key = 36, .grids = &four, .velocity = 120 },
            .{ .key = 39, .grids = &.{ "....6.......6...", "............6...", "....6.......6..3" }, .velocity = 98 },
            .{ .key = 42, .grids = &.{ "5.4.5.4.5.4.5.4.", "5343534353435343", "44.444.444.444.4" }, .velocity = 72 },
            .{ .key = 46, .grids = &.{ "..8...8...8...8.", "..8...8...8...83" }, .velocity = 90 },
            .{ .key = 37, .grids = &.{ "...5..4...5..4..", "..4..5..4..5..4.", ".....4....5...4." }, .velocity = 74 },
            .{ .key = 45, .grids = &.{ ".......4......4.", "...4.......4...." }, .velocity = 78 },
        },
        .bass = &.{
            .{ .grid = "..8...8...8...8.", .tones = "r", .gate = 55 },
            .{ .grid = ".687.687.687.687", .tones = "rrrrrrrrrrrrrrro", .gate = 45 },
            .{ .grid = "9..7..6.9..7..5.", .tones = "r..r..o.r..r..f.", .gate = 50 },
            .{ .grid = "..87..8...87..86", .tones = "..rr..r...rr..os", .gate = 50 },
        },
        .chords = &.{
            .{ .grid = "...8......6.....", .gate = 40 },
            .{ .grid = "......8.........", .gate = 60 },
            .{ .grid = "..7..6....7..6..", .gate = 30 },
        },
        .lead = &.{
            .{ .grid = "8..7..6...8..6..", .gate = 45 },
            .{ .grid = "..8..6..8..6..5.", .gate = 45 },
            .{ .grid = "8.....7..6....5.", .gate = 60 },
        },
    };
    all[@backingInt(Id.detroit)] = .{
        .name = "Detroit",
        .note = "Swung chords",
        .bpm = 126,
        .scales = &.{ dorian, minor },
        .swing = 14,
        .rate = 2,
        .levels = .{ 46, 55, 52, 56 },
        .progressions = &.{ .{ 0, 0, 3, 3 }, .{ 0, 0, 6, 6 }, .{ 0, 6, 3, 6 }, .{ 0, 0, 0, 0 } },
        .kit = &.{
            .{ .key = 36, .grids = &four, .velocity = 116 },
            .{ .key = 39, .grids = &backbeat, .velocity = 102 },
            .{ .key = 42, .grids = &.{ "64.464.464.464.4", "5454545454545454", "4.654.654.654.65" }, .velocity = 74 },
            .{ .key = 46, .grids = &.{ "..7...7...7...7.", "......7.......7." }, .velocity = 86 },
            .{ .key = 37, .grids = &.{ "...5..5....5....", "..5....5..5....." }, .velocity = 76 },
        },
        .bass = &.{
            .{ .grid = "9..7..6...8..7..", .tones = "r..r..o...f..r..", .gate = 60 },
            .{ .grid = "9.6..7..8..6..7.", .tones = "r.r..f..r..o..s.", .gate = 55 },
            .{ .grid = "..8..7..8..7..6.", .tones = "..r..r..o..r..f.", .gate = 60 },
        },
        .chords = &.{
            .{ .grid = "8..8..7.........", .gate = 55 },
            .{ .grid = "..8..7....8.....", .gate = 60 },
            .{ .grid = "8.....7..7......", .gate = 101 },
        },
        .lead = &.{
            .{ .grid = "8.....7..7..5...", .gate = 102 },
            .{ .grid = "..8..7..6...7...", .gate = 80 },
            .{ .grid = "8..6..8..6..7...", .gate = 60 },
        },
    };
    all[@backingInt(Id.acid)] = .{
        .name = "Acid",
        .note = "Sliding bass",
        .bpm = 130,
        .scales = &.{ minor, phrygian, dorian },
        .levels = .{ 24, 60, 26, 55 },
        .rate = 3,
        .span = 3,
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 5, 6 }, .{ 0, 0, 6, 0 } },
        .kit = &.{
            .{ .key = 36, .grids = &four, .velocity = 120 },
            .{ .key = 39, .grids = &backbeat, .velocity = 104 },
            .{ .key = 42, .grids = &.{ "5.4.5.4.5.4.5.4.", "5454545454545454" }, .velocity = 74 },
            .{ .key = 46, .grids = &.{ "..9...9...9...9.", "..9...9...9...94" }, .velocity = 94 },
            .{ .key = 37, .grids = &.{ "...5..5...5..5..", ".......5..5....." }, .velocity = 76 },
        },
        // Capitals slide into the next note.
        .bass = &.{
            .{ .grid = "967.967796.79678", .tones = "rrOrrtRorrOrfrRo", .gate = 48 },
            .{ .grid = "97.879.797.8796.", .tones = "rR.orr.oRr.tRof.", .gate = 45 },
            .{ .grid = "9.879.879.87968.", .tones = "r.Rorr.oRr.Orsr.", .gate = 45 },
            .{ .grid = "87.8877887.88778", .tones = "rorRrorTrorRfroO", .gate = 42 },
        },
        .chords = &.{ .{ .grid = "...8......7.....", .gate = 35 }, .{ .grid = "........8.......", .gate = 60 } },
        .lead = &.{ .{ .grid = "8.....8.....7...", .gate = 60 }, .{ .grid = "......8...8.....", .gate = 45 } },
    };
    all[@backingInt(Id.electro)] = .{
        .name = "Electro",
        .note = "Broken machine",
        .bpm = 128,
        .scales = &.{ minor, phrygian },
        .levels = .{ 50, 56, 34, 56 },
        .rate = 3,
        .span = 5,
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 5, 0, 6 }, .{ 0, 6, 5, 6 }, .{ 0, 0, 5, 6 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "9.....7...9.....", "9..8......9..7..", "9.....9...8..4..", "9..6..8...9....." }, .velocity = 120 },
            .{ .key = 38, .grids = &.{ "....9.......9...", "....9.......9..4", "....9..3....9..." }, .velocity = 112 },
            .{ .key = 42, .grids = &.{ "7565756575657565", "7.557.557.557.55", "7575757575757575" }, .velocity = 76 },
            .{ .key = 46, .grids = &.{ "..............7.", "......7.........", "..6.......6....." }, .velocity = 88 },
            .{ .key = 39, .grids = &.{ ".......4..4.....", "...4......4..4.." }, .velocity = 84 },
            .{ .key = 48, .grids = &.{ "..........4.4...", "...4...4........" }, .velocity = 82 },
        },
        .bass = &.{
            .{ .grid = "9..88.7..8..7.7.", .tones = "r..or.r..o..r.f.", .gate = 48 },
            .{ .grid = "9.78..8.9.78..7.", .tones = "r.ro..r.r.ro..s.", .gate = 45 },
            .{ .grid = "9..7..8...97..76", .tones = "r..r..o...rr..fs", .gate = 50 },
            .{ .grid = "9.7.8.7.9.7.8.77", .tones = "r.o.r.o.r.o.r.fo", .gate = 42 },
        },
        .chords = &.{
            .{ .grid = "8...............", .gate = 106 },
            .{ .grid = "......8.........", .gate = 45 },
            .{ .grid = "8..8............", .gate = 40 },
        },
        .lead = &.{
            .{ .grid = "8.67.86.8.67.6..", .gate = 45 },
            .{ .grid = "8..7..7.8..7..7.", .gate = 50 },
            .{ .grid = "..87..8...87..6.", .gate = 45 },
        },
    };
    all[@backingInt(Id.house)] = .{
        .name = "House",
        .note = "Offbeat hats",
        .bpm = 124,
        .scales = &.{ minor, dorian },
        .swing = 12,
        .length = 6,
        .levels = .{ 42, 55, 55, 55 },
        .progressions = &.{ .{ 0, 5, 2, 6 }, .{ 0, 3, 0, 6 }, .{ 0, 6, 3, 6 }, .{ 0, 0, 3, 6 }, .{ 0, 5, 3, 6 } },
        .kit = &.{
            .{ .key = 36, .grids = &four, .velocity = 118 },
            .{ .key = 39, .grids = &backbeat, .velocity = 106 },
            .{ .key = 42, .grids = &.{ "4..54..54..54..5", "5.4.5.4.5.4.5.4.", "4.454.454.454.45" }, .velocity = 72 },
            .{ .key = 46, .grids = &.{"..9...9...9...9."}, .velocity = 92 },
            .{ .key = 37, .grids = &.{ "...5..4..5....4.", ".5..4..5..4....." }, .velocity = 74 },
        },
        .bass = &.{
            .{ .grid = "9..7..7...8..7..", .tones = "r..r..o...r..f..", .gate = 60 },
            .{ .grid = "..8...8...8..78.", .tones = "..r...r...r..of.", .gate = 60 },
            .{ .grid = "9.....78..7..6.7", .tones = "r.....ro..r..f.s", .gate = 55 },
        },
        .chords = &.{
            .{ .grid = "9..8..7...8.....", .gate = 55 },
            .{ .grid = "..8..8....8..7..", .gate = 50 },
            .{ .grid = "9.....8..8......", .gate = 70 },
        },
        .lead = &.{
            .{ .grid = "8..7..6.7..5....", .gate = 70 },
            .{ .grid = "....8.7..7..6...", .gate = 75 },
            .{ .grid = "..8...7.8...6...", .gate = 101 },
        },
    };
    all[@backingInt(Id.deep)] = .{
        .name = "Deep House",
        .note = "Warm and slow",
        .bpm = 121,
        .scales = &.{ dorian, minor },
        .swing = 18,
        .length = 6,
        .levels = .{ 34, 48, 50, 50 },
        .progressions = &.{ .{ 0, 3, 0, 3 }, .{ 0, 6, 3, 3 }, .{ 0, 0, 3, 6 }, .{ 0, 2, 3, 6 } },
        .kit = &.{
            .{ .key = 36, .grids = &four, .velocity = 108 },
            .{ .key = 39, .grids = &.{ "....8.......8...", "....8.......8..3" }, .velocity = 88 },
            .{ .key = 42, .grids = &.{ "5.5.5.5.5.5.5.5.", "4.554.554.554.55" }, .velocity = 62 },
            .{ .key = 46, .grids = &.{ "..8...8...8...8.", "......7.......7." }, .velocity = 74 },
            .{ .key = 37, .grids = &.{ "...6..6...6.....", ".......6..6....." }, .velocity = 70 },
        },
        .bass = &.{
            .{ .grid = "9......7..8.....", .tones = "r......r..f.....", .gate = 102 },
            .{ .grid = "9..7......8..6..", .tones = "r..o......r..s..", .gate = 80 },
            .{ .grid = "..9..7....8...6.", .tones = "..r..r....o...f.", .gate = 90 },
        },
        .chords = &.{
            .{ .grid = "9......8........", .gate = 104 },
            .{ .grid = "..9..8..........", .gate = 102 },
            .{ .grid = "9.....8....7....", .gate = 85 },
        },
        .lead = &.{
            .{ .grid = "......8..7..6...", .gate = 102 },
            .{ .grid = "8.....7.........", .gate = 104 },
            .{ .grid = "....8..7....6...", .gate = 101 },
        },
    };
    all[@backingInt(Id.trance)] = .{
        .name = "Trance",
        .note = "Pads and arps",
        .bpm = 138,
        .scales = &.{minor},
        .length = 6,
        .levels = .{ 56, 58, 55, 55 },
        .span = 7,
        .progressions = &.{ .{ 0, 5, 2, 6 }, .{ 0, 5, 3, 6 }, .{ 5, 6, 0, 0 }, .{ 0, 2, 5, 6 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "9...9...9...9...", "9...9...9...9..3" }, .velocity = 120 },
            .{ .key = 39, .grids = &backbeat, .velocity = 106 },
            .{ .key = 42, .grids = &.{ "5.4.5.4.5.4.5.4.", "5454545454545454" }, .velocity = 70 },
            .{ .key = 46, .grids = &.{"..9...9...9...9."}, .velocity = 94 },
            .{ .key = 51, .grids = &.{ "4...4...4...4...", "..4...4...4...4." }, .velocity = 70 },
        },
        .bass = &.{
            .{ .grid = ".788.788.788.788", .tones = "rrrrrrrrrrrrrrro", .gate = 48 },
            .{ .grid = "..9...9...9...97", .tones = "..r...r...r...ro", .gate = 65 },
            .{ .grid = ".787.787.787.787", .tones = ".rro.rro.rro.rro", .gate = 45 },
        },
        .chords = &.{
            .{ .grid = "9...............", .gate = 115 },
            .{ .grid = "9..8..8..8..8...", .gate = 70 },
        },
        .lead = &.{
            .{ .grid = "8.77.77.8.77.7.6", .gate = 60 },
            .{ .grid = "8..7..7.8..7..7.", .gate = 80 },
            .{ .grid = "867.867.8676867.", .gate = 50 },
        },
    };
    all[@backingInt(Id.breaks)] = .{
        .name = "Breaks",
        .note = "Chopped drums",
        .bpm = 132,
        .scales = &.{ minor, dorian },
        .swing = 10,
        .levels = .{ 42, 55, 42, 56 },
        .rate = 3,
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 6, 0, 6 }, .{ 0, 5, 0, 6 }, .{ 0, 3, 0, 3 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "9.8.......97....", "9......7..9.....", "9.8....5..9..4.." }, .velocity = 118 },
            .{ .key = 38, .grids = &.{ "....9..5.5..9..4", "....9..4.5..9...", "....9.......9.45" }, .velocity = 112 },
            .{ .key = 42, .grids = &.{ "8.8.8.8.8.8.8.8.", "8.7.8.758.7.8.7." }, .velocity = 80 },
            .{ .key = 46, .grids = &.{ "..............6.", "......6.........", "..........6....." }, .velocity = 86 },
            .{ .key = 51, .grids = &.{ "4...4...4...4...", "..4...4...4...4." }, .velocity = 72 },
        },
        .bass = &.{
            .{ .grid = "9.....7..78.....", .tones = "r.....r..os.....", .gate = 80 },
            .{ .grid = "9..8....7.8..7..", .tones = "r..r....f.r..o..", .gate = 60 },
            .{ .grid = "9.7....8..8...6.", .tones = "r.r....o..r...s.", .gate = 70 },
        },
        .chords = &.{ .{ .grid = "...8..7.........", .gate = 50 }, .{ .grid = "8......7........", .gate = 101 }, .{ .grid = "......8......7..", .gate = 45 } },
        .lead = &.{ .{ .grid = "8..7....7.6.....", .gate = 70 }, .{ .grid = "....8.7....7..6.", .gate = 60 }, .{ .grid = "8.....7...7.6...", .gate = 75 } },
    };
    all[@backingInt(Id.jungle)] = .{
        .name = "Drum & Bass",
        .note = "Fast breaks",
        .bpm = 174,
        .scales = &.{ minor, dorian },
        .length = 6,
        .levels = .{ 36, 50, 50, 56 },
        .progressions = &.{ .{ 0, 0, 5, 5 }, .{ 0, 5, 2, 6 }, .{ 0, 0, 6, 5 }, .{ 0, 0, 3, 6 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "9.........9.....", "9.5.......9.....", "9......4..9....." }, .velocity = 120 },
            .{ .key = 38, .grids = &.{ "....9.......9...", "....9..4.4..9..4", "....9..5....9.4." }, .velocity = 114 },
            .{ .key = 42, .grids = &.{ "8.7.8.7.8.7.8.7.", "8.758.758.758.75" }, .velocity = 78 },
            .{ .key = 46, .grids = &.{ "......6.........", "..............6." }, .velocity = 82 },
            .{ .key = 51, .grids = &.{ "5...5...5...5...", "..5...5...5...5." }, .velocity = 72 },
        },
        .bass = &.{
            .{ .grid = "9.........8.....", .tones = "r.........f.....", .gate = 108 },
            .{ .grid = "9.....7...8..6..", .tones = "r.....r...o..s..", .gate = 103 },
            .{ .grid = "9..7..7...8.....", .tones = "r..o..r...f.....", .gate = 102 },
        },
        .chords = &.{ .{ .grid = "9...............", .gate = 115 }, .{ .grid = "..9.............", .gate = 108 }, .{ .grid = "9......7........", .gate = 101 } },
        .lead = &.{ .{ .grid = "8.....7.....6...", .gate = 104 }, .{ .grid = "....8.....7.....", .gate = 104 }, .{ .grid = "8..7..7.........", .gate = 101 } },
    };
    all[@backingInt(Id.hiphop)] = .{
        .name = "Hip-Hop",
        .note = "Lazy backbeat",
        .bpm = 88,
        .scales = &.{ minor, dorian, harmonic },
        .swing = 24,
        .length = 6,
        .levels = .{ 40, 50, 48, 54 },
        .progressions = &.{ .{ 0, 5, 3, 4 }, .{ 0, 0, 3, 3 }, .{ 0, 5, 0, 4 }, .{ 0, 3, 0, 3 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "9.....6.7.9.....", "9..6......97....", "9......78.......", "9.7.......9..5.." }, .velocity = 116 },
            .{ .key = 38, .grids = &.{ "....9.......9...", "....9.......9..4", "....9..4....9..." }, .velocity = 112 },
            .{ .key = 42, .grids = &.{ "8.7.8.7.8.7.8.7.", "8.7.8.758.7.8.75", "8.7.8.7.8.7.8557" }, .velocity = 76 },
            .{ .key = 46, .grids = &.{ "..............5.", "......5........." }, .velocity = 80 },
            .{ .key = 37, .grids = &.{ ".......5..5.....", "...5.......5...." }, .velocity = 72 },
        },
        .bass = &.{
            .{ .grid = "9.....7...8.....", .tones = "r.....r...f.....", .gate = 104 },
            .{ .grid = "9..7......87....", .tones = "r..r......os....", .gate = 102 },
            .{ .grid = "9.......8.....6.", .tones = "r.......r.....f.", .gate = 105 },
        },
        .chords = &.{ .{ .grid = "9...............", .gate = 112 }, .{ .grid = "9.....8.........", .gate = 104 }, .{ .grid = "..9.......8.....", .gate = 102 } },
        .lead = &.{ .{ .grid = "8..7....7.6.....", .gate = 101 }, .{ .grid = "....8.7.....7.6.", .gate = 80 }, .{ .grid = "8.7...6.........", .gate = 102 } },
    };
    all[@backingInt(Id.synthwave)] = .{
        .name = "Synthwave",
        .note = "Pulsing bass",
        .bpm = 108,
        .scales = &.{minor},
        .length = 6,
        .levels = .{ 44, 60, 55, 54 },
        .span = 6,
        .progressions = &.{ .{ 5, 6, 0, 0 }, .{ 0, 5, 2, 6 }, .{ 0, 2, 6, 5 }, .{ 0, 5, 6, 6 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "9...9...9...9...", "9.......9.......", "9.......9.7....." }, .velocity = 118 },
            .{ .key = 38, .grids = &.{"....9.......9..."}, .velocity = 116 },
            .{ .key = 42, .grids = &.{ "8.6.8.6.8.6.8.6.", "7575757575757575" }, .velocity = 74 },
            .{ .key = 46, .grids = &.{ "..............6.", "..5...5...5...5." }, .velocity = 82 },
            .{ .key = 47, .grids = &.{ "..............4.", "..........4.4..." }, .velocity = 92 },
        },
        .bass = &.{
            .{ .grid = "9.8.9.8.9.8.9.8.", .tones = "r.r.r.r.r.r.r.o.", .gate = 80 },
            .{ .grid = "9878987898789878", .tones = "rrorrrorrrorrrof", .gate = 55 },
            .{ .grid = "9.879.879.879.87", .tones = "r.ror.ror.ror.ro", .gate = 55 },
        },
        .chords = &.{ .{ .grid = "9...............", .gate = 115 }, .{ .grid = "9.....8.........", .gate = 105 } },
        .lead = &.{ .{ .grid = "8.....7...7.....", .gate = 104 }, .{ .grid = "8...7...7..6....", .gate = 102 }, .{ .grid = "8.7.7.6.8.7.6...", .gate = 80 } },
    };
    all[@backingInt(Id.ambient)] = .{
        .name = "Ambient",
        .note = "Sparse drums",
        .bpm = 84,
        .scales = &.{ lydian, major, dorian },
        .length = 6,
        .levels = .{ 40, 40, 50, 22 },
        .span = 7,
        .fills = false,
        .progressions = &.{ .{ 0, 4, 1, 1 }, .{ 0, 1, 0, 4 }, .{ 0, 3, 4, 3 }, .{ 0, 0, 3, 3 }, .{ 0, 4, 0, 4 } },
        .kit = &.{
            .{ .key = 36, .grids = &.{ "4...............", "5.........3....." }, .velocity = 74 },
            .{ .key = 37, .grids = &.{ "............8...", "......7.....6..." }, .velocity = 58 },
            .{ .key = 42, .grids = &.{ "..7...5...7...5.", "....7.......7.5." }, .velocity = 48 },
            .{ .key = 51, .grids = &.{ "8...............", "........8......." }, .velocity = 52 },
        },
        .bass = &.{ .{ .grid = "9...............", .tones = "r", .gate = 115 }, .{ .grid = "9.......7.......", .tones = "r.......f.......", .gate = 107 } },
        .chords = &.{.{ .grid = "9...............", .gate = 115 }},
        .lead = &.{ .{ .grid = "8.....8....7....", .gate = 106 }, .{ .grid = "...8......8...7.", .gate = 105 }, .{ .grid = "8..8..8..7..7...", .gate = 103 } },
    };
    all[@backingInt(Id.garage)] = .{
        .name = "UK Garage",
        .note = "Skipped kicks",
        .bpm = 132,
        .swing = 24,
        .scales = &.{ minor, dorian },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 3, 5, 4 }, .{ 0, 5, 2, 6 }, .{ 0, 0, 3, 4 } },
        .kit = &fallbackKit(.garage),
        .bass = &.{
            .{ .grid = "9..7..8...7..8..", .tones = "rofto", .gate = 92 },
            .{ .grid = "..8..7...9....7.", .tones = "rrofs", .gate = 101 },
        },
        .chords = &.{
            .{ .grid = "..8...7..8....7.", .gate = 48 },
            .{ .grid = "8.....7...8.....", .gate = 102 },
        },
        .lead = &.{
            .{ .grid = "...8..7.8..7....", .gate = 65 },
            .{ .grid = "8.7..7.....8..6.", .gate = 80 },
        },
    };
    all[@backingInt(Id.trap)] = .{
        .name = "Trap",
        .note = "Half time sub",
        .bpm = 142,
        .swing = 6,
        .scales = &.{ minor, harmonic },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 0, 5, 4 }, .{ 0, 5, 0, 6 }, .{ 0, 5, 3, 4 } },
        .kit = &fallbackKit(.trap),
        .bass = &.{
            .{ .grid = "9.....7...8....6", .tones = "rrofs", .gate = 104 },
            .{ .grid = "9..6....9.....7.", .tones = "rrrof", .gate = 106 },
        },
        .chords = &.{
            .{ .grid = "9...............", .gate = 114 },
            .{ .grid = "9.........8.....", .gate = 106 },
        },
        .lead = &.{
            .{ .grid = "8..6..7.....8..6", .gate = 77 },
            .{ .grid = "....8..7.8....7.", .gate = 94 },
        },
    };
    all[@backingInt(Id.footwork)] = .{
        .name = "Footwork",
        .note = "Stuttered bass",
        .bpm = 160,
        .swing = 10,
        .scales = &.{ minor, phrygian },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 0, 0, 5 }, .{ 0, 0, 5, 5 }, .{ 0, 5, 0, 3 } },
        .kit = &fallbackKit(.footwork),
        .bass = &.{
            .{ .grid = "9..8..7.9..7..8.", .tones = "rof", .gate = 44 },
            .{ .grid = "9.77...89.77..7.", .tones = "rrfo", .gate = 38 },
        },
        .chords = &.{
            .{ .grid = "..8....8..8..7..", .gate = 36 },
            .{ .grid = "8..7..8....8..7.", .gate = 45 },
        },
        .lead = &.{
            .{ .grid = "8..7..8....7..8.", .gate = 52 },
            .{ .grid = "..87..87....87..", .gate = 46 },
        },
    };
    all[@backingInt(Id.minimal)] = .{
        .name = "Minimal",
        .note = "Clipped echoes",
        .bpm = 126,
        .swing = 12,
        .scales = &.{ dorian, minor },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 3, 3 }, .{ 0, 0, 5, 0 } },
        .kit = &fallbackKit(.minimal),
        .bass = &.{
            .{ .grid = "..8...7...8....6", .tones = "rrrf", .gate = 47 },
            .{ .grid = "9......7..8..6..", .tones = "rors", .gate = 58 },
        },
        .chords = &.{
            .{ .grid = "...8.......7....", .gate = 39 },
            .{ .grid = "......8.......7.", .gate = 52 },
        },
        .lead = &.{
            .{ .grid = "..8......6....7.", .gate = 42 },
            .{ .grid = "8......6...8....", .gate = 56 },
        },
    };
    all[@backingInt(Id.dub)] = .{
        .name = "Dub Techno",
        .note = "Delayed stabs",
        .bpm = 122,
        .swing = 8,
        .scales = &.{ minor, dorian },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 0, 0, 3 }, .{ 0, 0, 3, 3 }, .{ 0, 5, 3, 0 } },
        .kit = &fallbackKit(.dub),
        .bass = &.{
            .{ .grid = "9.........7.....", .tones = "rrf", .gate = 106 },
            .{ .grid = "..9.......8...6.", .tones = "rrro", .gate = 103 },
        },
        .chords = &.{
            .{ .grid = "..8..6....8..6..", .gate = 69 },
            .{ .grid = "...8..6....8....", .gate = 101 },
        },
        .lead = &.{
            .{ .grid = "......8.......6.", .gate = 103 },
            .{ .grid = "8..........7....", .gate = 105 },
        },
    };
    all[@backingInt(Id.afro)] = .{
        .name = "Afro House",
        .note = "Cross rhythms",
        .bpm = 120,
        .swing = 9,
        .scales = &.{ dorian, minor },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 3, 6, 0 }, .{ 0, 5, 2, 6 }, .{ 0, 3, 3, 0 } },
        .kit = &fallbackKit(.afro),
        .bass = &.{
            .{ .grid = "9..7..8..7..8.6.", .tones = "rrfot", .gate = 78 },
            .{ .grid = "..8..7..9..7..8.", .tones = "rrtof", .gate = 84 },
        },
        .chords = &.{
            .{ .grid = "...8..7...8..7..", .gate = 76 },
            .{ .grid = "8.....7..8....7.", .gate = 101 },
        },
        .lead = &.{
            .{ .grid = "8..7..8.7..7..8.", .gate = 84 },
            .{ .grid = "..8..7...8..7.6.", .gate = 75 },
        },
    };
    all[@backingInt(Id.tribal)] = .{
        .name = "Tribal",
        .note = "Tom replies",
        .bpm = 128,
        .swing = 6,
        .scales = &.{ phrygian, minor },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 0, 0, 5 }, .{ 0, 0, 3, 0 }, .{ 0, 5, 0, 3 } },
        .kit = &fallbackKit(.tribal),
        .bass = &.{
            .{ .grid = "9..7..7.9..7..8.", .tones = "rrfo", .gate = 66 },
            .{ .grid = "..8...8..7..8..6", .tones = "rro", .gate = 52 },
        },
        .chords = &.{
            .{ .grid = "..8........7..6.", .gate = 48 },
            .{ .grid = "9.......8.......", .gate = 105 },
        },
        .lead = &.{
            .{ .grid = "...8..8....7..8.", .gate = 50 },
            .{ .grid = "8.....7..8....7.", .gate = 70 },
        },
    };
    all[@backingInt(Id.dembow)] = .{
        .name = "Reggaeton",
        .note = "Dembow bounce",
        .bpm = 96,
        .swing = 4,
        .scales = &.{ minor, major },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 5, 2, 6 }, .{ 0, 3, 6, 0 }, .{ 0, 4, 5, 3 } },
        .kit = &fallbackKit(.dembow),
        .bass = &.{
            .{ .grid = "9.....8.9.....8.", .tones = "rrfo", .gate = 102 },
            .{ .grid = "9..7..8....7..8.", .tones = "rrof", .gate = 86 },
        },
        .chords = &.{
            .{ .grid = "...8..8....8..8.", .gate = 56 },
            .{ .grid = "..8...7...8...7.", .gate = 78 },
        },
        .lead = &.{
            .{ .grid = "8..7..8...7..7..", .gate = 94 },
            .{ .grid = "..8..78.8.....7.", .gate = 84 },
        },
    };
    all[@backingInt(Id.disco)] = .{
        .name = "Disco",
        .note = "Octave stride",
        .bpm = 118,
        .swing = 6,
        .scales = &.{ major, dorian },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 3, 4, 0 }, .{ 0, 1, 4, 0 }, .{ 5, 0, 4, 3 } },
        .kit = &fallbackKit(.disco),
        .bass = &.{
            .{ .grid = "9.8.9.8.9.8.9.87", .tones = "rroorfoo", .gate = 78 },
            .{ .grid = "9..78.8.9..78.8.", .tones = "rfto", .gate = 65 },
        },
        .chords = &.{
            .{ .grid = "..8...8...8...8.", .gate = 63 },
            .{ .grid = "9..7..8...8..7..", .gate = 89 },
        },
        .lead = &.{
            .{ .grid = "8..7..7.8.7...8.", .gate = 93 },
            .{ .grid = "..8.7..68...7.8.", .gate = 85 },
        },
    };
    all[@backingInt(Id.funk)] = .{
        .name = "Funk",
        .note = "Muted 16ths",
        .bpm = 104,
        .swing = 17,
        .scales = &.{ dorian, major },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 0, 3, 3 }, .{ 0, 3, 0, 4 }, .{ 0, 1, 3, 0 } },
        .kit = &fallbackKit(.funk),
        .bass = &.{
            .{ .grid = "9..7..8..7.68...", .tones = "rtofr", .gate = 52 },
            .{ .grid = "9.6..7.89..7..6.", .tones = "rroft", .gate = 46 },
        },
        .chords = &.{
            .{ .grid = "...8.7....8..7..", .gate = 33 },
            .{ .grid = "..8....7.8....7.", .gate = 48 },
        },
        .lead = &.{
            .{ .grid = "...87....8..7..6", .gate = 57 },
            .{ .grid = "8..6..7...87..7.", .gate = 61 },
        },
    };
    all[@backingInt(Id.reggae)] = .{
        .name = "Reggae",
        .note = "Beat three",
        .bpm = 78,
        .swing = 14,
        .scales = &.{ major, minor },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 3, 4, 3 }, .{ 0, 5, 4, 3 }, .{ 0, 4, 5, 3 } },
        .kit = &fallbackKit(.reggae),
        .bass = &.{
            .{ .grid = "..8...7.9..7....", .tones = "rrfot", .gate = 102 },
            .{ .grid = "....8..69.....7.", .tones = "rrtfo", .gate = 104 },
        },
        .chords = &.{
            .{ .grid = "..9...9...9...9.", .gate = 36 },
            .{ .grid = "..87..8...87..8.", .gate = 32 },
        },
        .lead = &.{
            .{ .grid = "8.....7....8..7.", .gate = 101 },
            .{ .grid = "....8..78.....7.", .gate = 90 },
        },
    };
    all[@backingInt(Id.liquid)] = .{
        .name = "Liquid DnB",
        .note = "Airy breakbeat",
        .bpm = 174,
        .swing = 3,
        .scales = &.{ minor, dorian },
        .levels = .{ 48, 59, 51, 56 },
        .progressions = &.{ .{ 0, 5, 2, 6 }, .{ 0, 3, 5, 6 }, .{ 0, 3, 6, 0 } },
        .kit = &fallbackKit(.liquid),
        .bass = &.{
            .{ .grid = "9.........8...6.", .tones = "rrrof", .gate = 108 },
            .{ .grid = "9.....7.8..7....", .tones = "rrfot", .gate = 104 },
        },
        .chords = &.{
            .{ .grid = "9...............", .gate = 115 },
            .{ .grid = "9.....7...8.....", .gate = 104 },
        },
        .lead = &.{
            .{ .grid = "8...7..68.....7.", .gate = 103 },
            .{ .grid = "..8...7....8..7.", .gate = 101 },
        },
    };
    all[@backingInt(Id.hardgroove)] = .{
        .name = "Hardgroove",
        .note = "Techno toms",
        .bpm = 142,
        .scales = &.{ minor, dorian },
        .swing = 10,
        .levels = .{ 38, 58, 42, 61 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 3, 3 }, .{ 0, 6, 0, 3 } },
        .rate = 2,
        .span = 3,
        .kit = &fallbackKit(.hardgroove),
        .bass = &.{
            .{ .grid = ".78...87.78...86", .tones = ".rr...fr.rr...or", .gate = 51 },
            .{ .grid = "..87.7....87.7.6", .tones = "..ro.r....rr.f.s", .gate = 45 },
            .{ .grid = "9..7..8..7....8.9..7..8..7.6..8.", .tones = "r..r..f..o....r.r..r..f..r.t..o.", .gate = 55 },
        },
        .chords = &.{
            .{ .grid = "...8..6....8....", .gate = 36 },
            .{ .grid = "..7....8..7..6..", .gate = 41 },
            .{ .grid = ".......8......7.", .gate = 47 },
        },
        .lead = &.{
            .{ .grid = "...8.....7....6.", .gate = 46 },
            .{ .grid = "8..6..7......8..", .gate = 52 },
            .{ .grid = "..8..7....8..7.5", .gate = 37 },
        },
    };
    all[@backingInt(Id.electrofunk)] = .{
        .name = "Electrofunk",
        .note = "Robot replies",
        .bpm = 124,
        .scales = &.{ dorian, minor },
        .swing = 5,
        .levels = .{ 52, 60, 45, 56 },
        .progressions = &.{ .{ 0, 0, 3, 4 }, .{ 0, 0, 6, 3 }, .{ 0, 3, 0, 6 } },
        .rate = 3,
        .span = 7,
        .kit = &fallbackKit(.electrofunk),
        .bass = &.{
            .{ .grid = "9..8..7..78..8.6", .tones = "r..o..r..ft..o.s", .gate = 55 },
            .{ .grid = "9.78...79..8..76", .tones = "r.rf...or..o..tf", .gate = 49 },
            .{ .grid = "9..8.7....9..8..9..8.7....97..8.", .tones = "r..o.f....r..r..o..r.o....tr..o.", .gate = 61 },
        },
        .chords = &.{
            .{ .grid = "......8....7..8.", .gate = 44 },
            .{ .grid = "8..7......8.....", .gate = 64 },
            .{ .grid = "..8....7.....8..", .gate = 40 },
        },
        .lead = &.{
            .{ .grid = "8.67..8......8........8.8.76..8.", .gate = 48 },
            .{ .grid = "..87.8....87.8.7", .gate = 46 },
            .{ .grid = "8..7...8.76...8.", .gate = 65 },
        },
    };
    all[@backingInt(Id.italo)] = .{
        .name = "Italo Disco",
        .note = "Octave motor",
        .bpm = 122,
        .scales = &.{ minor, harmonic },
        .swing = 2,
        .levels = .{ 54, 62, 46, 56 },
        .progressions = &.{ .{ 0, 5, 6, 0 }, .{ 0, 5, 3, 4 }, .{ 0, 3, 5, 4 } },
        .rate = 2,
        .span = 7,
        .kit = &fallbackKit(.italo),
        .bass = &.{
            .{ .grid = "9787978797879786", .tones = "rrorrrorrrorrrof", .gate = 62 },
            .{ .grid = "9.879.879.879.86", .tones = "r.orr.orr.orf.os", .gate = 72 },
            .{ .grid = "987.987.987.9876", .tones = "rof.ror.fot.rros", .gate = 58 },
        },
        .chords = &.{
            .{ .grid = "9.......8.......", .gate = 107 },
            .{ .grid = "..8...7...8...7.", .gate = 80 },
            .{ .grid = "9......7..8.....", .gate = 102 },
        },
        .lead = &.{
            .{ .grid = "8.7.8.7.9..7..8.", .gate = 87 },
            .{ .grid = "8.....78..8.7.8.", .gate = 103 },
            .{ .grid = "..8.7.8.9...7.8...8.7.8.9......7", .gate = 88 },
        },
    };
    all[@backingInt(Id.pocket_funk)] = .{
        .name = "Pocket Funk",
        .note = "Swung ghosts",
        .bpm = 94,
        .scales = &.{ dorian, minor },
        .swing = 22,
        .levels = .{ 42, 52, 44, 52 },
        .progressions = &.{ .{ 0, 0, 0, 3 }, .{ 0, 0, 3, 3 }, .{ 0, 3, 0, 6 } },
        .rate = 2,
        .span = 5,
        .kit = &fallbackKit(.pocket_funk),
        .bass = &.{
            .{ .grid = "9.....8....7.8..", .tones = "r.....f....t.o..", .gate = 102 },
            .{ .grid = "9..6...8..7...8.", .tones = "r..r...f..o...t.", .gate = 76 },
            .{ .grid = "9.....8..7......9.....8....7..8.", .tones = "r.....f..o......r.....r....t..s.", .gate = 103 },
        },
        .chords = &.{
            .{ .grid = "...8.....7....8.", .gate = 29 },
            .{ .grid = ".....8.....8.7..", .gate = 39 },
            .{ .grid = "..7....8..7.....", .gate = 37 },
        },
        .lead = &.{
            .{ .grid = ".....8.7......8.", .gate = 70 },
            .{ .grid = "8......7..8..........7..8..7....", .gate = 103 },
            .{ .grid = "..8....7...8....", .gate = 64 },
        },
    };
    all[@backingInt(Id.ghettotech)] = .{
        .name = "Ghettotech",
        .note = "Fast kick cuts",
        .bpm = 152,
        .scales = &.{ minor, phrygian },
        .swing = 4,
        .levels = .{ 42, 62, 32, 61 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 6 }, .{ 0, 0, 3, 0 } },
        .rate = 2,
        .span = 3,
        .kit = &fallbackKit(.ghettotech),
        .bass = &.{
            .{ .grid = "9..8..8.9..8..87", .tones = "r..r..o.r..r..of", .gate = 61 },
            .{ .grid = "9..7..8...9..8..9..7..8...98...7", .tones = "r..o..r...r..r..r..o..r...ro...f", .gate = 70 },
            .{ .grid = "9.....8..78...8.", .tones = "r.....r..fo...r.", .gate = 102 },
            .{ .grid = "9.7...889.7...86", .tones = "r.r...otr.r...of", .gate = 53 },
        },
        .chords = &.{
            .{ .grid = ".......8.......8", .gate = 29 },
            .{ .grid = "..8.......8.....", .gate = 39 },
            .{ .grid = "8.............7.", .gate = 42 },
        },
        .lead = &.{
            .{ .grid = "8..8..7.........8..8..7....8..8.", .gate = 45 },
            .{ .grid = "..87......87....", .gate = 48 },
            .{ .grid = ".....8.8.....8.8", .gate = 53 },
            .{ .grid = "8.....8....7.8..", .gate = 61 },
        },
    };
    all[@backingInt(Id.hypnotic)] = .{
        .name = "Hypnotic",
        .note = "Techno cycles",
        .bpm = 132,
        .scales = &.{ phrygian, minor },
        .swing = 0,
        .levels = .{ 40, 54, 31, 53 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 3 }, .{ 0, 0, 6, 0 } },
        .rate = 2,
        .span = 3,
        .kit = &fallbackKit(.hypnotic),
        .bass = &.{
            .{ .grid = "..8..7....8..7..", .tones = "..r..r....r..r..", .gate = 86 },
            .{ .grid = ".78..78..78..78.", .tones = ".rr..rr..rr..rf.", .gate = 59 },
            .{ .grid = "..8..7..8..7..8..7..8..7..8..7..", .tones = "..r..r..r..r..f..r..r..r..r..r..", .gate = 68 },
        },
        .chords = &.{
            .{ .grid = "......8.........", .gate = 103 },
            .{ .grid = "...8.....................8......", .gate = 106 },
            .{ .grid = "..........8.....", .gate = 101 },
        },
        .lead = &.{
            .{ .grid = "8..7..6..8..7..6", .gate = 53 },
            .{ .grid = "..8....7....8....7....8....7....", .gate = 68 },
            .{ .grid = "8....7....8....7", .gate = 101 },
        },
    };
    all[@backingInt(Id.miami_bass)] = .{
        .name = "Miami Bass",
        .note = "Long sub hits",
        .bpm = 134,
        .scales = &.{ minor, dorian },
        .swing = 3,
        .levels = .{ 42, 58, 35, 58 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 3, 0 }, .{ 0, 0, 6, 0 } },
        .rate = 2,
        .span = 4,
        .kit = &fallbackKit(.miami_bass),
        .bass = &.{
            .{ .grid = "9.....8...9.....", .tones = "r.....r...f.....", .gate = 103 },
            .{ .grid = "9......8..9...7.", .tones = "r......o..r...f.", .gate = 102 },
            .{ .grid = "9.....8......8..9.....8...9.....", .tones = "r.....r......f..r.....o...r.....", .gate = 104 },
        },
        .chords = &.{
            .{ .grid = "....8.......8...", .gate = 46 },
            .{ .grid = "..8...........7.", .gate = 54 },
            .{ .grid = "......8....7....", .gate = 42 },
        },
        .lead = &.{
            .{ .grid = ".....8..7..8....", .gate = 60 },
            .{ .grid = "..8.7.8..................8..8..7", .gate = 75 },
            .{ .grid = "...8...7.....8.7", .gate = 50 },
        },
    };
    all[@backingInt(Id.nu_disco)] = .{
        .name = "Nu Disco",
        .note = "Loose upbeats",
        .bpm = 112,
        .scales = &.{ major, dorian },
        .swing = 12,
        .levels = .{ 47, 56, 51, 54 },
        .progressions = &.{ .{ 0, 3, 1, 4 }, .{ 5, 0, 3, 4 }, .{ 0, 1, 4, 0 } },
        .rate = 2,
        .span = 6,
        .kit = &fallbackKit(.nu_disco),
        .bass = &.{
            .{ .grid = "9..7..8.9.7..8..", .tones = "r..f..o.r.o..t..", .gate = 96 },
            .{ .grid = "9.8..7..9..7..8.", .tones = "r.o..r..r..f..o.", .gate = 102 },
            .{ .grid = "9..78.7...8..7..9..78.7...8...86", .tones = "r..rt.o...f..o..r..rt.o...f...ts", .gate = 79 },
        },
        .chords = &.{
            .{ .grid = "9.....8....7....", .gate = 103 },
            .{ .grid = "...8..7...8...7.", .gate = 65 },
            .{ .grid = "..8......8....7.", .gate = 102 },
        },
        .lead = &.{
            .{ .grid = "8....7.8..7...8.", .gate = 102 },
            .{ .grid = "..8.7..8.....8..", .gate = 93 },
            .{ .grid = "8..7..8.......7......7..8..7..8.", .gate = 90 },
        },
    };
    all[@backingInt(Id.slap_funk)] = .{
        .name = "Slap Funk",
        .note = "Octave pops",
        .bpm = 110,
        .scales = &.{ dorian, major },
        .swing = 11,
        .levels = .{ 46, 61, 48, 55 },
        .progressions = &.{ .{ 0, 0, 0, 3 }, .{ 0, 3, 0, 4 }, .{ 0, 1, 3, 4 } },
        .rate = 2,
        .span = 6,
        .kit = &fallbackKit(.slap_funk),
        .bass = &.{
            .{ .grid = "9..8.6.89..8..76", .tones = "r..o.r.or..o..fs", .gate = 38 },
            .{ .grid = "9.8...789.8..7.8", .tones = "r.o...frr.o..t.o", .gate = 45 },
            .{ .grid = "9..8..7.9..8.7..9..8..7.9.68..8.", .tones = "r..o..f.r..o.r..r..o..r.f.to..r.", .gate = 41 },
        },
        .chords = &.{
            .{ .grid = ".....8.7..8..7..", .gate = 25 },
            .{ .grid = "..8....8.7....8.", .gate = 32 },
            .{ .grid = "...7..8....7..8.", .gate = 36 },
        },
        .lead = &.{
            .{ .grid = "8..7......87.8..", .gate = 49 },
            .{ .grid = "......8..7.8..7.", .gate = 66 },
            .{ .grid = "..8..7.....8.7.6", .gate = 58 },
        },
    };
    all[@backingInt(Id.jit)] = .{
        .name = "Jit Breaks",
        .note = "Stop and go",
        .bpm = 162,
        .scales = &.{ minor, dorian },
        .swing = 7,
        .levels = .{ 46, 60, 35, 62 },
        .progressions = &.{ .{ 0, 0, 0, 0 }, .{ 0, 0, 3, 0 }, .{ 0, 6, 0, 0 } },
        .rate = 2,
        .span = 4,
        .kit = &fallbackKit(.jit),
        .bass = &.{
            .{ .grid = "9..8.7....9.....9..8.7....98..87", .tones = "r..o.r....f.....r..o.r....rr..of", .gate = 44 },
            .{ .grid = "9.87.....78..8..", .tones = "r.or.....fr..o..", .gate = 51 },
            .{ .grid = "9..8..8......87.", .tones = "r..r..o......fr.", .gate = 59 },
            .{ .grid = "9....78...8..8.7", .tones = "r....fo...r..o.r", .gate = 54 },
        },
        .chords = &.{
            .{ .grid = "...8.......8....", .gate = 34 },
            .{ .grid = "......8......8.7", .gate = 28 },
            .{ .grid = "8........8......", .gate = 44 },
        },
        .lead = &.{
            .{ .grid = "8.87.........8.7", .gate = 37 },
            .{ .grid = "...8.8....8.............8.87..8.", .gate = 49 },
            .{ .grid = "..8..7.8......87", .gate = 46 },
        },
    };
    break :blk all;
};

pub fn recipe(f: Flavor) *const Recipe {
    return &recipes[@backingInt(f.id)];
}
pub fn encode(f: Flavor) [2]u8 {
    return .{ @backingInt(f.id), @backingInt(f.part) };
}
pub fn decode(bytes: [2]u8) ?Flavor {
    if (bytes[0] >= recipes.len or bytes[1] >= part_names.len) return null;
    return .{ .id = @fromBackingInt(bytes[0]), .part = @fromBackingInt(bytes[1]) };
}

/// What a part does to a lane's density, for every kind of generated lane.
pub fn level(f: Flavor, role: Pattern.Role, density: u7) u7 {
    if (density == 0) return 0;
    const delta: i16 = switch (f.part) {
        .main => return density,
        .lift => switch (role) {
            .drums => 12,
            .melody, .chords => 6,
            .bass => 4,
        },
        .strip => switch (role) {
            .drums => if (f.id == .free) return 0 else -8,
            .bass => -24,
            .melody => 8,
            .chords => 8,
        },
        .peak => switch (role) {
            .drums => 16,
            .melody => 14,
            .chords, .bass => 8,
        },
    };
    return @intCast(std.math.clamp(@as(i16, density) + delta, 1, 100));
}

fn pick(seed: u16, salt: u32, n: usize) usize {
    return music.random(seed, 4096 + salt) % n;
}
/// Solid steps always play. Lighter ones move a little with the seed.
fn plays(grid: []const u8, seed: u16, salt: u32, i: u32, density: u7) ?u8 {
    return playsMark(grid[i % grid.len], seed, salt, i, density);
}
fn playsMark(ch: u8, seed: u16, salt: u32, i: u32, density: u7) ?u8 {
    if (ch == '.' or density == 0) return null;
    const weight = ch - '0';
    var threshold: i16 = 100 - 11 * @as(i16, weight);
    if (weight < 8) threshold += @as(i16, @intCast(music.random(seed, 8192 + salt * 64 + i % 16) % 19)) - 9;
    return if (density >= threshold) weight else null;
}

fn chordDegree(s: music.Settings, h: music.Harmony, clock: u32) i16 {
    return h.degree(s, h.slot(clock));
}
/// Any scale degree, below the tonic as well as above it.
fn pitchAt(scale: music.PitchSet, base: i16, degree: i16) u7 {
    const n: i16 = @popCount(scale.bits);
    const octave = @divFloor(degree, n);
    return @intCast(std.math.clamp(base + 12 * octave + @as(i16, @intCast(scale.interval(@intCast(@mod(degree, n))))), 0, 127));
}

/// One bar of melody, in scale degrees from the chord root. Beats land on
/// chord tones and the notes between them move by step.
fn motif(seed: u16, salt: u32, span: i8) [16]i8 {
    const tones = [_]i8{ -3, 0, 2, 4, 7 };
    var result: [16]i8 = undefined;
    var now: i8 = tones[1 + pick(seed, salt, 3)];
    for (&result, 0..) |*degree, i| {
        const r = music.random(seed, 16384 + salt * 32 + @as(u32, @intCast(i)));
        if (i % 4 == 0) {
            const aim = now + @as(i8, @intCast(r % 5)) - 2;
            var best: i8 = 0;
            for (tones) |tone| {
                if (tone <= span and tone >= -span and @abs(tone - aim) < @abs(best - aim)) best = tone;
            }
            now = best;
        } else {
            const move: i8 = ([_]i8{ 0, 1, -1, 1, -1, 1, -1, 2 })[r % 8];
            now += if (now + move > span or now + move < -@min(span, 3)) -move else move;
        }
        degree.* = now;
    }
    return result;
}

pub const Place = struct {
    lane: usize,
    role: Pattern.Role,
    index: u32, // in the lane's own loop
    clock: u32, // shared pattern time or the rotated lane position
    len: u32,
    harmony: music.Harmony,
    density: u7,
    force: bool = false,
};

// Substitutions operate on a single part, retaining the key, tempo and
// progression. Pattern rotation, density and gate edits still apply.
pub fn alternate(f: Flavor, role: Pattern.Role) ?Line {
    const lines = [3][3]Line{
        .{ .{ .grid = "8.6.8.7.8.7.9.7.", .gate = 82 }, .{ .grid = "9..7..8....7..8.....8..7.9..7.8.", .gate = 78 }, .{ .grid = "9......7....8...", .gate = 104 } },
        .{ .{ .grid = "9.8.9.8.9.8.9.87", .tones = "r.o.r.f.r.o.r.of", .gate = 68 }, .{ .grid = "9...9...9...9...", .tones = "r...t...f...s...", .gate = 96 }, .{ .grid = "..9..7.8..9..7.8", .tones = "rrof", .gate = 71 } },
        .{ .{ .grid = "..8..7....8..7.8", .gate = 42 }, .{ .grid = "9...............", .gate = 115 }, .{ .grid = "...9...8...9...8", .gate = 102 } },
    };
    const i = @backingInt(role);
    const a = f.alts[i];
    return if (a == 0 or role == .drums) null else lines[i][a - 1];
}

pub fn cell(f: Flavor, s: music.Settings, p: Place) Cell {
    const r = f.recipe();
    const layer: u32 = @intCast(p.lane / 4);
    const salt: u32 = @intCast(p.lane);
    const density = f.level(p.role, p.density);
    const i = p.index;
    const human: u7 = @intCast(music.random(s.seed, 20480 + salt * 64 + i % 64) % 9);
    const scale = music.sets[s.scale];
    const root: i16 = chordDegree(s, p.harmony, p.clock);
    var c = Cell{};
    switch (p.role) {
        .drums => {
            f.drums(&c, s.seed, p, density, layer, human);
            if (p.force and c.count == 0) c.add(42, 70 + human);
            c.gate = 50;
        },
        .bass => {
            const line = f.alternate(p.role) orelse if (layer > 0) Line{ .grid = "9.......8.......", .gate = 106 } else r.bass[pick(s.seed, 8, r.bass.len)];
            const hit = plays(line.grid, s.seed, salt, i, density);
            if (hit == null and !p.force) return c;
            var tone = line.tones[i % line.tones.len];
            if (f.part == .strip and tone != 'f') tone = 'r';
            // Light notes may trade the root for an octave or a fifth.
            if (tone == 'r' and i % 4 != 0 and layer == 0 and (hit orelse 9) < 8) switch (music.random(s.seed, 24576 + i % 16) % 8) {
                0 => tone = 'o',
                1 => tone = 'f',
                else => {},
            };
            const n: i16 = @popCount(scale.bits);
            const low = if (root > 3) root - n else root;
            const offset: i16 = switch (std.ascii.toLower(tone)) {
                'o' => n,
                't' => 2,
                'f' => 4,
                's' => -1,
                else => 0,
            };
            var degree = low + offset;
            if (f.alts[1] == 2 and i % 16 == 12 and f.part != .strip) {
                const next = chordDegree(s, p.harmony, (p.clock + 4) % (if (p.harmony.shared) @as(u32, s.steps()) else p.len));
                degree = (if (next > 3) next - n else next) - 1;
            }
            c.add(pitchAt(scale, 36 + @as(i16, s.tonic()), degree), if (i % 4 == 0) 110 else 88 + human);
            c.gate = if (std.ascii.isUpper(tone)) 101 else if (f.part == .strip) @max(line.gate, 103) else line.gate;
        },
        .chords => {
            const line = f.alternate(p.role) orelse if (layer > 0) Line{ .grid = "9...............", .gate = 115 } else if (f.part == .strip) Line{ .grid = "9...............", .gate = 115 } else r.chords[pick(s.seed, 9, r.chords.len)];
            const pad = f.alts[2] == 2;
            const span = music.Harmony.spans[p.harmony.rate];
            if (!p.force) {
                if (pad) {
                    if (density == 0 or p.clock % span != 0) return c;
                } else if (plays(line.grid, s.seed, salt, i, density) == null) return c;
            }
            for (p.harmony.voiced(s, p.harmony.slot(p.clock))[0..if (s.voices == 0) @as(usize, 3) else s.voices]) |pitch| c.add(@intCast(pitch), 78 + human + @as(u7, if (i % 8 == 0) 8 else 0));
            c.gate = if (pad) @intCast(99 + span) else line.gate;
        },
        .melody => {
            const line = f.alternate(p.role) orelse if (layer > 0) Line{ .grid = ([_][]const u8{ "....8.......7...", "8.......7.......", "..8.......7.....", "......8.....7..." })[pick(s.seed, 20 + salt, 4)], .gate = 102 } else r.lead[pick(s.seed, 10, r.lead.len)];
            if (plays(line.grid, s.seed, salt, i, density) == null and !p.force) return c;
            const n: i16 = @popCount(scale.bits);
            const low = if (root > 2) root - n else root;
            c.add(pitchAt(scale, 60 + @as(i16, s.tonic()), low + f.contour(s, p, line.grid, density, n)), if (i % 4 == 0) 104 else 84 + human);
            c.gate = line.gate;
        },
    }
    return c;
}

pub fn leadShape(f: Flavor, i: usize, n: i16) ?i16 {
    switch (f.alts[0]) {
        1 => return ([_]i16{ 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 6, n, n, 6, 5 })[i % 16],
        2 => return if (i % 32 < 16) ([_]i16{ 0, 0, 1, 1, 2, 3, 4, 4, 4, 3, 3, 2, 2, 1, 0, 0 })[i % 16] else ([_]i16{ 4, 4, 4, 4, 4, 3, 3, 2, 2, 2, 1, 1, 0, 1, 0, 0 })[i % 16],
        else => return null,
    }
}

fn contour(f: Flavor, s: music.Settings, p: Place, grid: []const u8, density: u7, n: i16) i16 {
    const i = p.index;
    const salt: u32 = 30 + @as(u32, @intCast(p.lane));
    if (s.mode == 0) if (f.leadShape(i, n)) |degree| return degree;
    switch (s.mode) {

        // Motif. The second half of every other bar answers the first, and
        // the last bar comes home.
        0 => {
            const bar = i / 16;
            const answer = bar % 2 == 1 and i % 16 >= 8;
            const bars = motif(s.seed, if (answer) salt + 100 else salt, f.recipe().span);
            if (p.len >= 32 and i + 4 >= p.len) return 0;
            return bars[i % 16];
        },
        // Arpeggio. Count the hits before this one in the bar.
        1 => {
            var hits: u32 = 0;
            for (i / 16 * 16..i) |j| hits += @intFromBool(plays(grid, s.seed, @intCast(p.lane), @intCast(j), density) != null);
            const up = [_]i16{ 0, 2, 4, n, 4, 2 };
            return up[hits % up.len];
        },
        2 => {
            const numbers = [_]i16{ 0, 1, 1, 2, 3, 5, 0, 5, 5, 2, 7, 1, 0, 1, 1, 2 };
            return numbers[i % 16];
        },
        3 => return @as(i16, @intCast(music.random(s.seed, 28672 + salt * 64 + i) % 10)) - 2,
    }
}

fn drums(f: Flavor, c: *Cell, seed: u16, p: Place, density: u7, layer: u32, human: u7) void {
    const r = f.recipe();
    const i = p.index;
    const last = r.fills and p.len >= 16 and i + 4 >= p.len and layer == 0 and f.part != .strip;
    // A loop turns around on its last beat. Some seeds leave it alone.
    const fill: u32 = if (last) music.random(seed, 4200) % (if (f.part == .peak) @as(u32, 4) else 6) else 9;
    const beat = i + 4 -| p.len;
    for (r.kit, 0..) |drum, voice| {
        if (c.count == 3) return;
        if (layer > 0) {
            // Added drum lanes take one percussion voice each.
            if (voice != (if (r.kit.len > 4) 4 + (layer - 1) % (r.kit.len - 4) else r.kit.len - 1)) continue;
        } else if (f.part == .strip and voice < 2) continue;
        if (fill == 0 and voice == 0 and beat > 0) continue;
        if (voice == 2 and r.kit.len > 3) {
            // An open hat replaces the closed one.
            const open = r.kit[3];
            if (open.key == 46 and plays(open.grids[pick(seed, 43, open.grids.len)], seed, 203, i, density) != null) continue;
        }
        const grid = drum.grids[pick(seed, @intCast(40 + voice), drum.grids.len)];
        // Extra percussion lanes keep their voice audible at any density.
        const depth: u7 = if (layer > 0) @min(100, @as(u8, density) + 20) else density;
        const v_id = if (voice < 2) voice else voice + 1;
        // A percussion-only lane keeps its anchor in the sparse variation.
        const alt = if (layer > 0 and f.alts[3] == 1) @as(u2, 0) else f.alts[3];
        const mark = Kit.alternateMark(alt, v_id, i, grid[i % grid.len]) orelse continue;
        const weight = playsMark(mark, seed, @intCast(200 + voice + layer * 8), i, depth) orelse continue;
        var v: i16 = drum.velocity;
        if (weight < 6 and voice < 2) v -= 42;
        if (voice >= 2 and i % 4 != 0) v -= if (i % 2 == 0) 4 else 14;
        c.add(drum.key, @intCast(std.math.clamp(v + human - 4, 1, 127)));
    }
    if (!last or c.count == 3) return;
    const extra: ?[2]u7 = switch (fill) {
        0 => if (beat > 0) .{ r.kit[1].key, @intCast(64 + 14 * beat) } else null,
        1 => if (beat > 0) .{ ([_]u7{ 48, 48, 45, 41 })[beat], @intCast(84 + 6 * beat) } else null,
        2 => if (beat == 3) .{ 46, 92 } else null,
        else => null,
    };
    if (extra) |hit| {
        for (0..c.count) |j| if (c.pitch(j) == hit[0]) return;
        c.add(hit[0], hit[1]);
    }
}

/// Triads to avoid: a diminished or augmented fifth sounds like a mistake
/// in most of these styles.
fn stable(s: music.Settings, progression: [4]u8) bool {
    const scale = music.sets[s.scale];
    for (progression) |d| if (scale.interval(d + 4) - scale.interval(d) != 7) return false;
    return true;
}

/// New chords for a seed, unless the progression was written by hand.
pub fn reharmonize(f: Flavor, s: music.Settings, seed: u16, h: *music.Harmony) void {
    const all = f.recipe().progressions;
    if (all.len == 0) return;
    const known = for (all) |progression| {
        if (std.meta.eql(progression, h.degrees)) break true;
    } else false;
    if (!known) return;
    h.degrees = f.chooseChords(s, seed);
}
fn chooseChords(f: Flavor, s: music.Settings, seed: u16) [4]u8 {
    const all = f.recipe().progressions;
    const first = pick(seed, 7, all.len);
    for (0..all.len) |i| {
        const choice = all[(first + i) % all.len];
        if (stable(s, choice)) return choice;
    }
    return @splat(0);
}

/// The drum preset that belongs to each style. Plain engine has none.
pub fn drumPreset(id: Id) u8 {
    const name = switch (id) {
        .free => return 0,
        .techno => "Warehouse",
        .detroit => "Detroit",
        .acid => "Acid Drive",
        .electro => "Electro Pulse",
        .house => "Classic House",
        .deep => "Deep Swing",
        .trance => "Trance Drive",
        .breaks => "Big Break",
        .jungle => "Jungle Roller",
        .hiphop => "Boom Bap",
        .synthwave => "Gated Snare",
        .ambient => "Dust",
        .garage => "UK Garage",
        .trap => "Trap Hats",
        .footwork => "Footwork",
        .minimal => "Minimal Tick",
        .dub => "Dub Techno",
        .afro => "Afro Groove",
        .tribal => "Tribal",
        .dembow => "Dembow",
        .disco => "Disco",
        .funk => "Funk",
        .reggae => "One Drop",
        .liquid => "Liquid DnB",
        .hardgroove => "Hardgroove",
        .electrofunk => "Electrofunk",
        .italo => "Italo Disco",
        .pocket_funk => "Pocket Funk",
        .ghettotech => "Ghettotech",
        .hypnotic => "Hypnotic",
        .miami_bass => "Miami Bass",
        .nu_disco => "Nu Disco",
        .slap_funk => "Slap Funk",
        .jit => "Jit Breaks",
    };
    for (Kit.presets, 0..) |preset, i| if (std.mem.eql(u8, preset.name, name)) return @intCast(i);
    unreachable;
}

/// Dress a pattern in a style. Locked steps, lane routing and the root stay.
pub fn apply(p: *Pattern, old: music.Settings, id: Id, seed: u16) music.Settings {
    var s = old.stored();
    s.seed = seed;
    const before = p.flavor;
    p.flavor = .{ .id = id, .part = before.part, .alts = before.alts };
    @import("score.zig").clear(p);
    p.generator = .{};
    for (p.lanes[0..p.count], p.tracks[0..p.count]) |*lane, *track| {
        lane.* = .{ .mute = lane.mute, .solo = lane.solo };
        _ = track;
    }
    for (&p.cells) |*lane| for (lane) |*c| {
        if (!c.locked) c.* = .{};
    };
    p.kit.load(&s, drumPreset(id));
    const r = p.flavor.recipe();
    if (id == .free) {
        p.harmony = .{};
        return s;
    }
    s.scale = r.scales[pick(seed, 6, r.scales.len)];
    s.swing = r.swing;
    s.length = r.length;
    s.mode = 0;
    s.melody, s.bass, s.chords, s.drums = r.levels;
    for (&s.levels, 4..) |*l, i| l.* = r.levels[@backingInt(p.tracks[i].role)];
    p.harmony = .{ .degrees = p.flavor.chooseChords(s, seed), .rate = r.rate, .voicing = r.voicing, .shared = true };
    return s;
}

const testing = std.testing;

fn each(comptime body: fn (Pattern, music.Settings) anyerror!void) !void {
    for (std.enums.values(Id)) |id| {
        if (id == .free) continue;
        for (0..60) |seed| for (std.enums.values(Part)) |part| {
            var p = Pattern{};
            while (p.count < 8) _ = p.add();
            const s = apply(&p, .{ .root = @intCast(seed % 12) }, id, @intCast(seed * 977 + 13));
            p.flavor.part = part;
            try body(p, s);
        };
    }
}

test "acid and electro drum styles retain their saved kit indices" {
    try std.testing.expectEqual(@as(u8, 5), drumPreset(.acid));
    try std.testing.expectEqual(@as(u8, 6), drumPreset(.electro));
    try std.testing.expectEqualStrings("Acid Drive", Kit.presets[drumPreset(.acid)].name);
    try std.testing.expectEqualStrings("Electro Pulse", Kit.presets[drumPreset(.electro)].name);
}

test "every flavor stays in key, keeps stable chords and lands on chord tones" {
    try each(struct {
        fn check(p: Pattern, s: music.Settings) !void {
            const key = music.sets[s.scale].transpose(s.root);
            for (0..4) |part| {
                const triad = p.harmony.chord(s, @intCast(part));
                const pcs = music.PitchSet.from(&.{ @intCast(triad[0] % 12), @intCast(triad[1] % 12), @intCast(triad[2] % 12) });
                const root = music.sets[s.scale].interval(p.harmony.degree(s, part)) + s.root;
                try testing.expect(pcs.contains(@intCast(root % 12)) and pcs.contains(@intCast((root + 7) % 12)));
            }
            for (0..p.count) |lane| for (0..s.steps()) |i| {
                const c = p.cell(s, p.at(s, lane, @intCast(i)));
                var stored = c;
                stored.manual = true;
                try testing.expect(stored.valid(lane));
                if (p.tracks[lane].role == .drums) {
                    for (0..c.count) |v| try testing.expect(c.pitch(v) >= 36 and c.pitch(v) <= 51);
                    continue;
                }
                for (0..c.count) |v| try testing.expect(key.contains(c.pitch(v)));
                if (p.tracks[lane].role != .melody or i % 4 != 0 or c.count == 0) continue;
                const degree_now = p.harmony.degree(s, p.harmony.slot(@intCast(i)));
                var tones = music.PitchSet{ .bits = 0 };
                for ([_]u8{ 0, 2, 4 }) |d| tones.bits |= music.PitchSet.from(&.{@intCast(music.sets[s.scale].interval(degree_now + d) % 12)}).bits;
                try testing.expect(tones.transpose(s.root).contains(c.pitch(0)));
            };
        }
    }.check);
}

test "dance flavors keep their kick and backbeat, and a break drops them" {
    for ([_]Id{ .techno, .house, .trance, .acid, .hardgroove, .hypnotic, .italo }) |id| for (0..40) |seed| {
        var p = Pattern{};
        const s = apply(&p, .{}, id, @intCast(seed * 331));
        for (0..4) |beat| {
            const c = p.cell(s, p.at(s, 3, @intCast(beat * 4)));
            try testing.expectEqual(36, c.pitch(0));
        }
        p.flavor.part = .strip;
        for (0..s.steps()) |i| {
            const c = p.cell(s, p.at(s, 3, @intCast(i)));
            for (0..c.count) |v| try testing.expect(c.pitch(v) != 36);
        }
    };
    // Density only adds hits, and zero is silent.
    var p = Pattern{};
    var s = apply(&p, .{}, .electro, 5);
    for (0..32) |i| {
        var last: u3 = 0;
        for (0..101) |d| {
            s.drums = @intCast(d);
            s.bass = @intCast(d);
            const c = p.cell(s, p.at(s, 1, @intCast(i)));
            if (d == 0) try testing.expectEqual(0, c.count);
            try testing.expect(c.count >= last);
            last = c.count;
        }
    }
}

test "ghettotech keeps the claps while the kick doubles and jit changes on bar two" {
    for ([_]Id{ .ghettotech, .jit }) |id| for (0..64) |seed| {
        var p = Pattern{};
        const s = apply(&p, .{}, id, @intCast(seed * 991));
        const place = p.kitPlace(s, 3);
        var kicks: [2]u16 = @splat(0);
        for (0..32) |i| {
            const step: i64 = @intCast(i);
            if (i % 8 == 4) try testing.expect(p.kit.play(place, 2, step) != null);
            if (p.kit.play(place, 0, step) != null) kicks[i / 16] |= @as(u16, 1) << @intCast(i % 16);
        }
        if (id == .jit) {
            try testing.expect(kicks[0] != kicks[1]);
        } else {
            try testing.expect(kicks[0] & (kicks[0] << 1) != 0);
        }
    };
}

test "seeds change the music inside a flavor without changing its settings" {
    for (std.enums.values(Id)) |id| {
        if (id == .free) continue;
        var different: usize = 0;
        var previous: [4][64]Cell = undefined;
        for (0..24) |seed| {
            var p = Pattern{};
            const s = apply(&p, .{}, id, @intCast(seed * 2099 + 7));
            var now: [4][64]Cell = @splat(@splat(.{}));
            for (&now, 0..) |*lane, l| for (lane[0..s.steps()], 0..) |*c, i| {
                c.* = p.cell(s, p.at(s, l, @intCast(i)));
            };
            if (seed > 0 and !std.meta.eql(now, previous)) different += 1;
            previous = now;
            // No lane is empty at the density the style chose.
            for (0..3) |l| {
                var hits: usize = 0;
                for (now[l][0..s.steps()]) |c| hits += @intFromBool(c.count > 0);
                try testing.expect(hits > 0);
            }
        }
        try testing.expectEqual(23, different);
    }
}

test "all alternates are playable on their own, on added lanes and in combination" {
    for (std.enums.values(Id)) |id| {
        var p = Pattern{};
        while (p.count < 8) _ = p.add();
        var s = apply(&p, .{}, id, 301);
        s.voices = 7;
        for (1..4) |a| {
            p.flavor.alts = @splat(@intCast(a));
            for (0..8) |l| {
                var heard = false;
                for (0..s.steps()) |i| {
                    const c = p.cell(s, p.at(s, l, @intCast(i)));
                    if (c.count == 0) continue;
                    heard = true;
                    var saved = c;
                    saved.manual = true;
                    try testing.expect(saved.valid(l));
                    if (l % 4 == 2) try testing.expectEqual(7, c.count);
                }
                if (l != 7) try testing.expect(heard);
            }
        }
    }
}

test "styled chords follow lane rotation and wraps unless harmony uses shared time" {
    var p = Pattern{};
    var s = apply(&p, .{ .root = 0 }, .garage, 44);
    s.scale = 0;
    s.voices = 7;
    p.harmony = .{ .degrees = .{ 0, 3, 4, 0 }, .rate = 1 };
    p.lanes[2] = .{ .length = 8, .rotate = 2 };
    const local = p.generated(s, p.at(s, 2, 8), true);
    try testing.expectEqual(53, local.pitch(0));
    p.harmony.shared = true;
    const shared = p.generated(s, p.at(s, 2, 8), true);
    try testing.expectEqual(55, shared.pitch(0));
}

test "sustained pads change with both the pattern roots and the Library progression" {
    var p = Pattern{};
    var s = apply(&p, .{ .root = 0 }, .garage, 44);
    s.scale = 0;
    s.voices = 6;
    p.flavor.alts[2] = 2;
    p.harmony = .{ .degrees = .{ 0, 3, 4, 0 }, .rate = 2, .shared = true };
    const pad = p.cell(s, p.at(s, 2, 8));
    try testing.expectEqual(6, pad.count);
    try testing.expectEqual(53, pad.pitch(0));
    try testing.expectEqual(8, p.span(s, 2, pad.gate));
    p.generator.progression = @import("generator.zig").find(.chords, "ii_v_i").?;
    const dominant = p.cell(s, p.at(s, 2, 8));
    try testing.expectEqual(6, dominant.count);
    try testing.expectEqual(7, dominant.pitch(0) % 12);
}
