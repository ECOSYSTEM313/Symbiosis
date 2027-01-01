//! What a Protein can be built from. Each block is a small piece of signal processing
//! with inputs and one output. Which of them somebody is offered depends on what is
//! being built: a filter needs no oscillators.
const std = @import("std");

/// What a Protein is.
pub const Sort = enum {
    osc,
    filter,
    effect,
    control,
    pub fn name(x: Sort) []const u8 {
        return switch (x) {
            .osc => "Oscillator",
            .filter => "Filter",
            .effect => "Effect",
            .control => "Modulator",
        };
    }
    /// What comes in, in the order of the jacks.
    pub fn inputs(x: Sort) []const []const u8 {
        return switch (x) {
            .osc => &.{ "pitch", "gate", "fm", "mod" },
            .filter => &.{ "in", "cutoff", "pitch", "mod" },
            .effect => &.{ "in", "side", "mod" },
            .control => &.{ "gate", "pitch", "in", "mod" },
        };
    }
    pub fn about(x: Sort, input: usize) []const u8 {
        const word = x.inputs()[input];
        const all = [_][2][]const u8{
            .{ "pitch", "The note, in octaves from middle C" },
            .{ "gate", "1 while the key is down, otherwise 0" },
            .{ "fm", "Bends the pitch, in octaves" },
            .{ "mod", "Whatever is plugged into MOD" },
            .{ "in", "The sound that comes in" },
            .{ "cutoff", "Moves the cutoff, in octaves" },
            .{ "side", "A second sound to listen to" },
        };
        return for (all) |a| {
            if (std.mem.eql(u8, a[0], word)) break a[1];
        } else unreachable;
    }
    /// How many voices play side by side.
    pub fn voices(x: Sort) usize {
        return if (x == .effect) 1 else 8;
    }
};
pub const Shelf = enum {
    sources,
    filters,
    time,
    shape,
    control,
    maths,
    stereo,
    pub fn name(x: Shelf) []const u8 {
        return switch (x) {
            .sources => "Sources",
            .filters => "Filters",
            .time => "Delays",
            .shape => "Shapers",
            .control => "Control",
            .maths => "Maths",
            .stereo => "Stereo",
        };
    }
};
/// The compiler uses these numbers to match state between edits. Append new operations.
pub const Op = enum {
    sine,
    saw,
    pulse,
    tri,
    swarm,
    sync,
    tubes,
    noise,
    low,
    high,
    band,
    notch,
    ladder,
    howl,
    logic,
    bridge,
    low1,
    high1,
    ring,
    lowgate,
    delay,
    comb,
    diffuse,
    tune,
    shift,
    tanh,
    fold,
    crush,
    thin,
    env,
    decay,
    slope,
    lfo,
    drift,
    chaos,
    ramp,
    beat,
    follow,
    slew,
    hold,
    random,
    count,
    euclid,
    steps,
    riff,
    pick,
    hz,
    octaves,
    db,
    decibels,
    clip,
    mix,
    min,
    max,
    abs,
    floor,
    wrap,
    sqrt,
    left,
    right,
    mono,
    stereo,
    pan,
    add,
    sub,
    mul,
    div,
    neg,
    more,
    less,
    /// What something was one frame before: known already, or still to come.
    last,
    load,
    keep,
    swingphase,
    stutter,
    polar,
    compand,
    shiftreg,
    spreadcv,
    gatedelay,
    burst,
    drop,
    onset,
    grain,
};
pub const most_args = 5;
/// Without a number of its own, an argument has to be there.
pub const Arg = struct { name: []const u8, usual: ?f32 = null };
pub const Block = struct {
    shelf: Shelf,
    what: []const u8,
    args: []const Arg,
    sorts: std.enums.EnumSet(Sort) = .full,
    /// Remembers something from frame to frame.
    cell: bool = false,
    /// Holds sound back, for as long as this argument says in milliseconds.
    line: ?u8 = null,
};
fn need(comptime name: []const u8) Arg {
    return .{ .name = name };
}
fn usual(comptime name: []const u8, v: f32) Arg {
    return .{ .name = name, .usual = v };
}
const sounding = std.enums.EnumSet(Sort).initMany(&.{ .osc, .filter, .effect });
const tone = std.enums.EnumSet(Sort).initMany(&.{.osc});
const echo = std.enums.EnumSet(Sort).initMany(&.{ .osc, .filter, .effect });
/// Null for what cannot be written as a function.
pub fn of(op: Op) ?*const Block {
    return switch (op) {
        .add, .sub, .mul, .div, .neg, .more, .less, .last, .load, .keep => null,
        else => table.getPtrConst(op),
    };
}
const none = Block{ .shelf = .maths, .what = "", .args = &.{} };
const table = std.enums.EnumArray(Op, Block).initDefault(none, .{
    .sine = .{ .shelf = .sources, .what = "A pure tone. SHIFT moves its phase, in turns", .args = &.{ need("pitch"), usual("shift", 0) }, .sorts = tone, .cell = true },
    .saw = .{ .shelf = .sources, .what = "A saw wave without aliasing", .args = &.{need("pitch")}, .sorts = tone, .cell = true },
    .pulse = .{ .shelf = .sources, .what = "A pulse wave. WIDTH goes from 0 to 1", .args = &.{ need("pitch"), usual("width", 0.5) }, .sorts = tone, .cell = true },
    .tri = .{ .shelf = .sources, .what = "A triangle wave", .args = &.{need("pitch")}, .sorts = tone, .cell = true },
    .swarm = .{ .shelf = .sources, .what = "Seven saw waves, SPREAD apart in cents, in stereo", .args = &.{ need("pitch"), usual("spread", 20) }, .sorts = tone, .cell = true },
    .sync = .{ .shelf = .sources, .what = "A saw that begins anew each time BASE comes around", .args = &.{ need("pitch"), need("base") }, .sorts = tone, .cell = true },
    .tubes = .{ .shelf = .sources, .what = "A gas tube, BY times below the pitch. LOCK holds it there", .args = &.{ need("pitch"), usual("by", 2), usual("lock", 0.5) }, .sorts = tone, .cell = true },
    .noise = .{ .shelf = .sources, .what = "White noise", .args = &.{}, .cell = true },
    .low = .{ .shelf = .filters, .what = "Lets lows through. RES goes from 0 to 1", .args = &.{ need("in"), need("hz"), usual("res", 0) }, .sorts = sounding, .cell = true },
    .high = .{ .shelf = .filters, .what = "Lets highs through", .args = &.{ need("in"), need("hz"), usual("res", 0) }, .sorts = sounding, .cell = true },
    .band = .{ .shelf = .filters, .what = "Lets through what is around HZ", .args = &.{ need("in"), need("hz"), usual("res", 0.5) }, .sorts = sounding, .cell = true },
    .notch = .{ .shelf = .filters, .what = "Takes out what is around HZ", .args = &.{ need("in"), need("hz"), usual("res", 0.3) }, .sorts = sounding, .cell = true },
    .ladder = .{ .shelf = .filters, .what = "Four stages with a warm loop, 24 dB per octave", .args = &.{ need("in"), need("hz"), usual("res", 0.3) }, .sorts = sounding, .cell = true },
    .howl = .{ .shelf = .filters, .what = "Two bare amplifiers, 12 dB per octave. Howls at RES 1", .args = &.{ need("in"), need("hz"), usual("res", 0.5) }, .sorts = sounding, .cell = true },
    .logic = .{ .shelf = .filters, .what = "Logic chips as a filter, dirty when loud, 12 dB", .args = &.{ need("in"), need("hz"), usual("res", 0.5) }, .sorts = sounding, .cell = true },
    .bridge = .{ .shelf = .filters, .what = "A string of diodes, 12 dB. Screams from RES 0.8 on", .args = &.{ need("in"), need("hz"), usual("res", 0.5) }, .sorts = sounding, .cell = true },
    .low1 = .{ .shelf = .filters, .what = "A gentle lowpass, 6 dB per octave", .args = &.{ need("in"), need("hz") }, .cell = true },
    .high1 = .{ .shelf = .filters, .what = "A gentle highpass, which also takes out DC", .args = &.{ need("in"), need("hz") }, .cell = true },
    .ring = .{ .shelf = .filters, .what = "Rings at HZ for so many MS when something strikes it", .args = &.{ need("in"), need("hz"), usual("ms", 500) }, .sorts = sounding, .cell = true },
    .lowgate = .{ .shelf = .filters, .what = "LEVEL lights a lamp. Its glow opens loudness and highs", .args = &.{ need("in"), need("level"), usual("ms", 200) }, .sorts = sounding, .cell = true },
    .delay = .{ .shelf = .time, .what = "The same sound later", .args = &.{ need("in"), need("ms") }, .sorts = echo, .line = 1 },
    .comb = .{ .shelf = .time, .what = "A delay that feeds itself. BACK stays below 1", .args = &.{ need("in"), need("ms"), usual("back", 0.7) }, .sorts = echo, .line = 1 },
    .diffuse = .{ .shelf = .time, .what = "Smears a sound without coloring it, for reverbs", .args = &.{ need("in"), need("ms"), usual("back", 0.6) }, .sorts = echo, .line = 1 },
    .tune = .{ .shelf = .time, .what = "Higher or lower by SEMITONES, cut into grains of MS", .args = &.{ need("in"), need("semitones"), usual("ms", 60) }, .sorts = echo, .cell = true, .line = 2 },
    .shift = .{ .shelf = .time, .what = "Moves every tone by as many HZ, so they go out of tune", .args = &.{ need("in"), need("hz") }, .sorts = sounding, .cell = true },
    .tanh = .{ .shelf = .shape, .what = "Rounds off what is too loud", .args = &.{need("in")} },
    .fold = .{ .shelf = .shape, .what = "Folds back whatever goes beyond 1", .args = &.{need("in")} },
    .crush = .{ .shelf = .shape, .what = "Only so many BITS are left", .args = &.{ need("in"), usual("bits", 6) } },
    .thin = .{ .shelf = .shape, .what = "Only so many frames per second are left", .args = &.{ need("in"), usual("hz", 8000) }, .cell = true },
    .env = .{ .shelf = .control, .what = "An envelope from 0 to 1. Times in milliseconds", .args = &.{ need("gate"), usual("attack", 5), usual("decay", 300), usual("sustain", 0.5), usual("release", 200) }, .cell = true },
    .decay = .{ .shelf = .control, .what = "Jumps to 1 with each gate, and falls", .args = &.{ need("gate"), usual("ms", 300) }, .cell = true },
    .slope = .{ .shelf = .control, .what = "Up to 1 and down again. With AGAIN at 1, over and over", .args = &.{ need("gate"), usual("rise", 50), usual("fall", 300), usual("again", 0) }, .cell = true },
    .lfo = .{ .shelf = .control, .what = "A slow sine from -1 to 1", .args = &.{ usual("hz", 1), usual("shift", 0) }, .cell = true },
    .drift = .{ .shelf = .control, .what = "Wanders between -1 and 1, HZ times per second", .args = &.{usual("hz", 0.5)}, .cell = true },
    .chaos = .{ .shelf = .control, .what = "Circles that never repeat. Left and right differ", .args = &.{usual("hz", 1)}, .cell = true },
    .ramp = .{ .shelf = .control, .what = "Goes from 0 to 1 again and again. GATE sets it back", .args = &.{ need("hz"), usual("gate", 0) }, .cell = true },
    .beat = .{ .shelf = .control, .what = "Goes from 0 to 1 in so many BEATS of the song", .args = &.{usual("beats", 1)} },
    .follow = .{ .shelf = .control, .what = "How loud something is", .args = &.{ need("in"), usual("ms", 50) }, .cell = true },
    .slew = .{ .shelf = .control, .what = "Takes its time to follow", .args = &.{ need("in"), usual("ms", 20) }, .cell = true },
    .hold = .{ .shelf = .control, .what = "Keeps what was there when GATE rose", .args = &.{ need("in"), need("gate") }, .cell = true },
    .random = .{ .shelf = .control, .what = "Another number from -1 to 1 each time GATE rises", .args = &.{need("gate")}, .cell = true },
    .count = .{ .shelf = .control, .what = "Counts gates from 0, and begins again at OF", .args = &.{ need("gate"), usual("of", 4) }, .cell = true },
    .euclid = .{ .shelf = .control, .what = "Lets HITS of so many gates through, evenly spread", .args = &.{ need("gate"), usual("hits", 3), usual("of", 8), usual("turn", 0) }, .cell = true },
    .steps = .{ .shelf = .control, .what = "Four digits a beat: 0 rests, 1 plays, 2 is loud", .args = &.{ need("gate"), usual("one", 1000), usual("two", 1000), usual("three", 1000), usual("four", 1000) }, .cell = true },
    .riff = .{ .shelf = .control, .what = "Repeats OF random values. CHANGE lets in new ones", .args = &.{ need("gate"), usual("of", 8), usual("change", 0) }, .cell = true },
    .pick = .{ .shelf = .control, .what = "WHICH decides: 0 is A, 1 is B, and so on", .args = &.{ need("which"), need("a"), need("b"), usual("c", 0), usual("d", 0) } },
    .hz = .{ .shelf = .maths, .what = "From octaves to hertz. 0 is middle C", .args = &.{need("pitch")} },
    .octaves = .{ .shelf = .maths, .what = "From a factor to octaves. 2 is one, 3 is a fifth more", .args = &.{need("factor")} },
    .db = .{ .shelf = .maths, .what = "From decibels to a factor", .args = &.{need("db")} },
    .decibels = .{ .shelf = .maths, .what = "From a factor to decibels", .args = &.{need("factor")} },
    .clip = .{ .shelf = .maths, .what = "Never below LOW, never above HIGH", .args = &.{ need("in"), usual("low", -1), usual("high", 1) } },
    .mix = .{ .shelf = .maths, .what = "From A to B, as T goes from 0 to 1", .args = &.{ need("a"), need("b"), usual("t", 0.5) } },
    .min = .{ .shelf = .maths, .what = "The lower one", .args = &.{ need("a"), need("b") } },
    .max = .{ .shelf = .maths, .what = "The higher one", .args = &.{ need("a"), need("b") } },
    .abs = .{ .shelf = .maths, .what = "Without its sign", .args = &.{need("in")} },
    .floor = .{ .shelf = .maths, .what = "The whole number below", .args = &.{need("in")} },
    .wrap = .{ .shelf = .maths, .what = "Only what is behind the point", .args = &.{need("in")} },
    .sqrt = .{ .shelf = .maths, .what = "The square root", .args = &.{need("in")} },
    .left = .{ .shelf = .stereo, .what = "The left side on both", .args = &.{need("in")} },
    .right = .{ .shelf = .stereo, .what = "The right side on both", .args = &.{need("in")} },
    .mono = .{ .shelf = .stereo, .what = "Both sides together", .args = &.{need("in")} },
    .stereo = .{ .shelf = .stereo, .what = "One for the left and one for the right", .args = &.{ need("left"), need("right") } },
    .pan = .{ .shelf = .stereo, .what = "Moves a sound from -1, left, to 1, right", .args = &.{ need("in"), need("to") } },
    .swingphase = .{ .shelf = .control, .what = "Moves the offbeat in each pair of steps along a ramp", .args = &.{ need("phase"), usual("pairs", 2), usual("amount", 0.35) } },
    .stutter = .{ .shelf = .control, .what = "Repeats a ramp per step. REVERSE flips every other repeat", .args = &.{ need("phase"), usual("steps", 4), usual("repeats", 2), usual("reverse", 0) } },
    .polar = .{ .shelf = .maths, .what = "Rotates X and Y. OUTPUT 0 X, 1 Y, 2 radius, 3 angle in turns", .args = &.{ need("x"), need("y"), usual("turn", 0), usual("output", 0) } },
    .compand = .{ .shelf = .shape, .what = "Positive CURVE compresses, negative expands. LAW 0 mu, 1 A", .args = &.{ need("in"), usual("curve", 0.7), usual("law", 0) } },
    .shiftreg = .{ .shelf = .control, .what = "CLOCK shifts eight held values. TAP picks one from 1 to 8", .args = &.{ need("in"), need("clock"), usual("tap", 1), usual("feedback", 0), usual("reverse", 0) }, .cell = true },
    .spreadcv = .{ .shelf = .control, .what = "Adds SPREAD times OFFSET and a common SHIFT to the input", .args = &.{ need("in"), usual("spread", 0.5), usual("offset", 0.75), usual("shift", 0) } },
    .gatedelay = .{ .shelf = .time, .what = "Delays a gate by MS, with sharp edges at the nearest frame", .args = &.{ need("gate"), usual("ms", 125) }, .line = 1 },
    .burst = .{ .shelf = .control, .what = "GATE starts 1 to 32 pulses. GAP and WIDTH in milliseconds", .args = &.{ need("gate"), usual("count", 3), usual("gap", 12), usual("width", 1) }, .cell = true },
    .drop = .{ .shelf = .control, .what = "Holds at 1 then falls to 0. CURVE 1 linear, 2 squared", .args = &.{ need("gate"), usual("ms", 60), usual("hold", 2.5), usual("curve", 2) }, .cell = true },
    .onset = .{ .shelf = .control, .what = "A pulse on a loud peak. REARM needs this many quiet ms", .args = &.{ need("in"), usual("threshold", 0.2), usual("rearm", 25) }, .cell = true },
    .grain = .{ .shelf = .time, .what = "GATE replays the last MS once, with soft edges. 1 reverses", .args = &.{ need("in"), need("gate"), usual("ms", 40), usual("reverse", 0) }, .cell = true, .line = 2 },
});
/// Whether this sort is offered a block.
pub fn suits(op: Op, sort: Sort) bool {
    return (of(op) orelse return false).sorts.contains(sort);
}
pub fn find(word: []const u8) ?Op {
    const op = std.meta.stringToEnum(Op, word) orelse return null;
    return if (of(op) != null) op else null;
}
test "every block is explained, and its inputs have names" {
    for (std.enums.values(Op)) |op| {
        const b = of(op) orelse continue;
        try std.testing.expect(b.what.len > 0 and b.what.len <= 60 and b.args.len <= most_args);
        var optional = false;
        for (b.args) |a| {
            try std.testing.expect(a.name.len > 0);
            // Whatever can be left out stands at the end.
            try std.testing.expect(!optional or a.usual != null);
            optional = a.usual != null;
        }
        try std.testing.expect(b.sorts.count() > 0);
    }
    try std.testing.expect(suits(.saw, .osc) and !suits(.saw, .filter) and suits(.ladder, .filter) and !suits(.ladder, .control));
    try std.testing.expect(find("add") == null and find("keep") == null and find("low") == .low);
    for (std.enums.values(Sort)) |s| for (0..s.inputs().len) |i| try std.testing.expect(s.about(i).len > 0);
}
