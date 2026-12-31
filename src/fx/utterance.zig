//! Utterance: a talking toy. It speaks the way the speech chips of the late 1970s
//! did. A voice is cut into frames of 25 ms, and of each only its loudness, its pitch
//! and the shape of the mouth are kept, the shape as ten numbers that are rounded to a
//! few steps. Out of those it is built anew, 8000 times a second, from a chirp for the
//! voice and a coin toss for the hiss. By itself it says letters, numbers and the lyrics
//! of the song, or spells their words first.
//!
//! The method is linear predictive coding. The table of sounds and the chirp are our own,
//! and how words are said comes from the dictionary in src/words.
//!
//! In the app its own words are recordings first, made ahead of time by our own voice
//! (see src/words/voice.zig), and the chip hears them as it hears a voice, which is how
//! such toys got their words. Where there are none, it puts them together from its
//! table.
const std = @import("std");
const words = @import("words");
const Phone = words.phone.Phone;
const Said = words.phone.Sound;
const Recital = words.Recital;
const Spoken = words.Spoken;
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Utterance = @This();

/// The poles of the mouth, and how often the chip makes a number.
const order = 10;
const speed = 8000;
/// Numbers in one frame at the usual clock.
const frame = 200;
/// The pitch that the recordings are spoken at, in numbers of the chip.
const usual_period = 72;
/// How long a voice is looked at, for its shape and for its pitch.
const look = 240;
const long = 400;
const shortest = 20;
const longest = 160;

pub const Source = enum {
    voice,
    alphabet,
    numbers,
    random,
    words,
    spell,
    pub const names = [_][]const u8{ "Voice", "Alphabet", "Numbers", "Random", "Words", "Spell" };
};
const step_names = [_][]const u8{ "1/8", "1/4", "1/2", "1/1" };
/// In beats.
const steps = [step_names.len]f64{ 0.5, 1, 2, 4 };

/// What is kept of one frame.
pub const Frame = struct {
    /// Zero is silence, then fifteen steps of 3 dB.
    energy: u4 = 0,
    /// Numbers from one opening of the cords to the next. Zero is a hiss.
    period: u8 = 0,
    shape: [order]f32 = @splat(0),
    /// Half steps by which a word of the toy is above its note here.
    lift: f32 = 0,
};
/// How many steps each of the ten numbers of the shape has. A hiss keeps four.
const levels = [order]f32{ 32, 32, 16, 16, 16, 16, 16, 8, 8, 8 };
/// Rounded in the angle, so that the steps are fine where the number is near one.
fn rounded(k: f32, n: usize) f32 {
    const half = levels[n] / 2;
    const turn = std.math.asin(std.math.clamp(k, -1, 1)) / (std.math.pi / 2.0);
    const at = @min(half - 1, @max(-half + 1, @round(turn * half)));
    return @sin(at / half * (std.math.pi / 2.0));
}
fn loudness(rms: f32) u4 {
    if (!(rms > 0.004)) return 0;
    return @intFromFloat(std.math.clamp(@round(15 + d.decibels(rms / 0.5) / 3), 1, 15));
}
fn loud(energy: u4) f32 {
    if (energy == 0) return 0;
    return 0.5 * d.linear((@as(f32, @floatFromInt(energy)) - 15) * 3);
}
/// One of 63 pitches, each the same ratio from the next.
fn tuned(period: f32) u8 {
    const span = @log(@as(f32, longest) / shortest);
    const at = @round(std.math.clamp(@log(period / shortest) / span, 0, 1) * 62);
    return @intFromFloat(@round(shortest * @exp(at / 62 * span)));
}

/// One push of the cords: a sweep from low to high that dies away.
const chirp = blk: {
    @setEvalBranchQuota(10000);
    var a: [40]f32 = undefined;
    for (&a, 0..) |*x, i| {
        const t = @as(f32, @floatFromInt(i)) / a.len;
        x.* = @sin(std.math.pi * (1.5 * t + 6 * t * t)) * (1 - t) * (1 - t);
    }
    break :blk a;
};
const chirp_power = blk: {
    var sum: f32 = 0;
    for (chirp) |x| sum += x * x;
    break :blk sum;
};

/// The shape of a mouth that is as much like itself later as these numbers say.
fn shapeOf(r: *const [order + 1]f64) [order]f32 {
    var a: [order + 1]f64 = @splat(0);
    var k: [order]f32 = @splat(0);
    var left = r[0];
    for (1..order + 1) |i| {
        if (!(left > 1e-12)) break;
        var sum = r[i];
        for (1..i) |j| sum += a[j] * r[i - j];
        const x = std.math.clamp(-sum / left, -0.99, 0.99);
        const old = a;
        for (1..i) |j| a[j] = old[j] + x * old[i - j];
        a[i] = x;
        left *= 1 - x * x;
        k[i - 1] = @floatCast(x);
    }
    return k;
}
/// The shape of a mouth that rings at these pitches, each so wide. One of nothing hertz
/// is left out.
fn shapeAt(rings: []const [2]f32) [order]f32 {
    var a: [order + 1]f64 = @splat(0);
    a[0] = 1;
    var n: usize = 0;
    for (rings) |ring| {
        if (ring[0] <= 0 or n + 2 > order) continue;
        const r = @exp(-std.math.pi * @as(f64, ring[1]) / speed);
        const one = -2 * r * @cos(std.math.tau * @as(f64, ring[0]) / speed);
        const two = r * r;
        n += 2;
        var i = n;
        while (i > 0) : (i -= 1) a[i] += one * a[i - 1] + if (i > 1) two * a[i - 2] else 0;
    }
    var k: [order]f32 = @splat(0);
    var i = n;
    while (i > 0) : (i -= 1) {
        const x = std.math.clamp(a[i], -0.99, 0.99);
        k[i - 1] = @floatCast(x);
        const old = a;
        for (1..i) |j| a[j] = (old[j] - x * old[i - j]) / (1 - x * x);
    }
    return k;
}

/// A piece of a sound of speech: where the mouth rings, what drives it, and for how
/// many frames.
const Part = struct {
    at: [3]f32 = .{ 0, 0, 0 },
    /// Where it goes, if it moves.
    to: ?[3]f32 = null,
    voiced: bool = true,
    energy: u4 = 12,
    frames: u8 = 3,
    /// Where the second ring of a neighbour leans to, if it does. Lips pull it down,
    /// and the back of the mouth up.
    lean: f32 = 0,
};
const gap: Part = .{ .energy = 0, .frames = 2 };
fn open(comptime at: [3]f32) []const Part {
    return &.{.{ .at = at, .frames = 6 }};
}
fn moving(comptime at: [3]f32, comptime to: [3]f32) []const Part {
    return &.{.{ .at = at, .to = to, .frames = 8 }};
}
fn hum(comptime at: [3]f32, comptime lean: f32) []const Part {
    return &.{.{ .at = at, .energy = 10, .frames = 3, .lean = lean }};
}
fn hiss(comptime at: [3]f32, comptime energy: u4, comptime frames: u8, comptime lean: f32) []const Part {
    return &.{.{ .at = at, .voiced = false, .energy = energy, .frames = frames, .lean = lean }};
}
/// The mouth closes, and opens with a puff.
fn burst(comptime at: [3]f32, comptime energy: u4, comptime lean: f32) []const Part {
    return &.{ gap, .{ .at = at, .voiced = false, .energy = energy, .frames = 2, .lean = lean } };
}
fn buzzed(comptime at: [3]f32, comptime energy: u4, comptime frames: u8, comptime lean: f32) []const Part {
    return &.{.{ .at = at, .energy = energy, .frames = frames, .lean = lean }};
}
const lips = 900;
const teeth = 1700;
const back = 2200;

fn parts(p: Phone) []const Part {
    return switch (p) {
        .aa => open(.{ 730, 1090, 2440 }),
        .ae => open(.{ 660, 1720, 2410 }),
        .ah => open(.{ 640, 1190, 2390 }),
        .ao => open(.{ 570, 840, 2410 }),
        .aw => moving(.{ 730, 1100, 2440 }, .{ 340, 900, 2240 }),
        .ay => moving(.{ 730, 1090, 2440 }, .{ 350, 2100, 2700 }),
        .eh => open(.{ 530, 1840, 2480 }),
        .er => open(.{ 490, 1350, 1690 }),
        .ey => moving(.{ 530, 1840, 2480 }, .{ 300, 2200, 2900 }),
        .ih => open(.{ 390, 1990, 2550 }),
        .iy => open(.{ 270, 2290, 3010 }),
        .ow => moving(.{ 500, 880, 2500 }, .{ 320, 870, 2240 }),
        .oy => moving(.{ 570, 840, 2410 }, .{ 350, 2100, 2700 }),
        .uh => open(.{ 440, 1020, 2240 }),
        .uw => open(.{ 300, 870, 2240 }),
        .b => &.{ .{ .at = .{ 250, 900, 2200 }, .energy = 8, .frames = 2, .lean = lips }, .{ .at = .{ 0, 900, 2200 }, .voiced = false, .energy = 7, .frames = 1, .lean = lips } },
        .d => &.{ .{ .at = .{ 280, 1700, 2600 }, .energy = 8, .frames = 2, .lean = teeth }, .{ .at = .{ 0, 2600, 3500 }, .voiced = false, .energy = 8, .frames = 1, .lean = teeth } },
        .g => &.{ .{ .at = .{ 250, 1900, 2500 }, .energy = 8, .frames = 2, .lean = back }, .{ .at = .{ 0, 1800, 2600 }, .voiced = false, .energy = 8, .frames = 1, .lean = back } },
        .p => burst(.{ 0, 900, 2200 }, 10, lips),
        .t => burst(.{ 0, 2600, 3500 }, 11, teeth),
        .k => burst(.{ 0, 1800, 2600 }, 11, back),
        .ch => &.{ gap, .{ .at = .{ 0, 2000, 2800 }, .voiced = false, .energy = 11, .frames = 4, .lean = 1900 } },
        .jh => &.{ gap, .{ .at = .{ 280, 1700, 2600 }, .energy = 8, .frames = 2, .lean = teeth }, .{ .at = .{ 0, 2000, 2800 }, .voiced = false, .energy = 10, .frames = 3, .lean = 1900 } },
        .f => hiss(.{ 0, 1500, 3300 }, 8, 3, lips),
        .th => hiss(.{ 0, 1800, 3400 }, 7, 3, teeth),
        .s => hiss(.{ 0, 2700, 3600 }, 11, 4, teeth),
        .sh => hiss(.{ 0, 2000, 2800 }, 11, 4, 1900),
        .hh => hiss(.{ 700, 1400, 2500 }, 8, 2, 0),
        .v => buzzed(.{ 280, 1300, 2500 }, 9, 3, lips),
        .dh => buzzed(.{ 300, 1600, 2600 }, 9, 2, teeth),
        .z => buzzed(.{ 280, 1700, 3500 }, 9, 4, teeth),
        .zh => buzzed(.{ 300, 1900, 2800 }, 9, 4, 1900),
        .m => hum(.{ 250, 1000, 2200 }, lips),
        .n => hum(.{ 260, 1500, 2500 }, teeth),
        .ng => hum(.{ 260, 2000, 2400 }, back),
        .l => hum(.{ 360, 1300, 2700 }, 0),
        .r => hum(.{ 420, 1300, 1600 }, 0),
        .w => &.{.{ .at = .{ 300, 800, 2200 }, .to = .{ 450, 1000, 2300 }, .frames = 3 }},
        .y => &.{.{ .at = .{ 270, 2290, 3010 }, .to = .{ 320, 2000, 2700 }, .frames = 3 }},
    };
}

/// Sounds that are written down here, with the stress on each vowel but the dull one.
fn plainly(comptime list: []const Phone) []const Said {
    return comptime blk: {
        var out: [list.len]Said = undefined;
        for (&out, list) |*x, p| x.* = .{ .phone = p, .stress = if (p == .ah or !p.vowel()) .none else .first };
        const all = out;
        break :blk &all;
    };
}
const letters = [26][]const Said{
    plainly(&.{.ey}),        plainly(&.{ .b, .iy }),                       plainly(&.{ .s, .iy }),
    plainly(&.{ .d, .iy }),  plainly(&.{.iy}),                             plainly(&.{ .eh, .f }),
    plainly(&.{ .jh, .iy }), plainly(&.{ .ey, .ch }),                      plainly(&.{.ay}),
    plainly(&.{ .jh, .ey }), plainly(&.{ .k, .ey }),                       plainly(&.{ .eh, .l }),
    plainly(&.{ .eh, .m }),  plainly(&.{ .eh, .n }),                       plainly(&.{.ow}),
    plainly(&.{ .p, .iy }),  plainly(&.{ .k, .y, .uw }),                   plainly(&.{ .aa, .r }),
    plainly(&.{ .eh, .s }),  plainly(&.{ .t, .iy }),                       plainly(&.{ .y, .uw }),
    plainly(&.{ .v, .iy }),  plainly(&.{ .d, .ah, .b, .ah, .l, .y, .uw }), plainly(&.{ .eh, .k, .s }),
    plainly(&.{ .w, .ay }),  plainly(&.{ .z, .iy }),
};
const digits = [10][]const Said{
    plainly(&.{ .z, .ih, .r, .ow }), plainly(&.{ .w, .ah, .n }),          plainly(&.{ .t, .uw }),
    plainly(&.{ .th, .r, .iy }),     plainly(&.{ .f, .ao, .r }),          plainly(&.{ .f, .ay, .v }),
    plainly(&.{ .s, .ih, .k, .s }),  plainly(&.{ .s, .eh, .v, .ah, .n }), plainly(&.{ .ey, .t }),
    plainly(&.{ .n, .ay, .n }),
};
/// What it says when the song has no lyrics.
const Own = struct { []const u8, []const Said };
const own_words = [_]Own{
    .{ "hello", plainly(&.{ .hh, .ah, .l, .ow }) },
    .{ "music", plainly(&.{ .m, .y, .uw, .z, .ih, .k }) },
    .{ "signal", plainly(&.{ .s, .ih, .g, .n, .ah, .l }) },
    .{ "tape", plainly(&.{ .t, .ey, .p }) },
    .{ "echo", plainly(&.{ .eh, .k, .ow }) },
    .{ "drum", plainly(&.{ .d, .r, .ah, .m }) },
    .{ "bass", plainly(&.{ .b, .ey, .s }) },
    .{ "light", plainly(&.{ .l, .ay, .t }) },
    .{ "spell", plainly(&.{ .s, .p, .eh, .l }) },
    .{ "sound", plainly(&.{ .s, .aw, .n, .d }) },
    .{ "night", plainly(&.{ .n, .ay, .t }) },
    .{ "machine", plainly(&.{ .m, .ah, .sh, .iy, .n }) },
};

/// Most sounds of one thing that is said.
const most = 48;
/// What the toy is saying, and which frame comes next. The sounds are its own copy, as
/// the lyrics can change while they are said.
const Phrase = struct {
    sounds: [most]Said = undefined,
    len: u8 = 0,
    sound: u8 = 0,
    part: u8 = 0,
    at: u8 = 0,
    /// Frames said, and all of them.
    done: u16 = 0,
    total: u16 = 0,
    /// The last vowel is drawn out.
    last: u8 = 0,
    /// Where the mouth was, for what comes to lean on.
    was: [3]f32 = .{ 0, 0, 0 },
    lean: f32 = 0,

    fn of(list: []const Said) Phrase {
        var x = Phrase{ .len = @intCast(@min(most, list.len)) };
        @memcpy(x.sounds[0..x.len], list[0..x.len]);
        for (x.sounds[0..x.len], 0..) |sound, i| {
            if (sound.phone.vowel()) x.last = @intCast(i);
        }
        for (0..x.len) |i| {
            for (parts(x.sounds[i].phone)) |p| x.total += x.lasts(i, p);
        }
        return x;
    }
    /// Frames of a part of the sound at this place.
    fn lasts(x: *const Phrase, i: usize, p: Part) u8 {
        const sound = x.sounds[i];
        if (!sound.phone.vowel()) return p.frames;
        const n = if (sound.stress == .none) p.frames * 2 / 3 else p.frames;
        return n + @as(u8, if (i == x.last) 2 else 0);
    }
    fn next(x: *Phrase, lilt: f32) Frame {
        if (x.sound >= x.len) return .{};
        const sound = x.sounds[x.sound];
        const list = parts(sound.phone);
        const now = list[x.part];
        const frames = x.lasts(x.sound, now);
        const share = @as(f32, @floatFromInt(x.at)) / @as(f32, @floatFromInt(frames));
        var at = now.at;
        if (now.to) |to| for (&at, to) |*a, goal| {
            a.* += (goal - a.*) * share;
        };
        // The mouth does not jump: it comes from where it was.
        if (now.voiced and x.at < 2) {
            const held: f32 = if (x.at == 0) 0.5 else 0.2;
            for (&at, x.was) |*a, was| {
                if (was > 0 and a.* > 0) a.* += (was - a.*) * held;
            }
            if (x.lean > 0 and at[1] > 0) at[1] += (x.lean - at[1]) * held;
        }
        // A voice falls towards the end of a word, and rises a little on what it
        // stresses.
        const along = @as(f32, @floatFromInt(x.done)) / @as(f32, @floatFromInt(@max(1, x.total)));
        const stressed: f32 = if (sound.phone.vowel() and sound.stress == .first) 1.5 else 0;
        const lift = lilt * (2 - 6 * along + stressed);
        var energy = now.energy;
        if (sound.phone.vowel()) energy = if (sound.stress == .none) 12 else 14;
        if (now.voiced and now.energy > 0) x.was = at;
        if (now.lean > 0) {
            x.lean = now.lean;
        } else if (now.voiced and energy > 0) x.lean = 0;
        x.done += 1;
        x.at += 1;
        if (x.at >= frames) {
            x.at = 0;
            x.part += 1;
            if (x.part >= list.len) {
                x.part = 0;
                x.sound += 1;
            }
        }
        const wide: [3]f32 = if (now.voiced) .{ 70, 100, 140 } else .{ 400, 450, 600 };
        return .{
            // The table is loud. Two steps down leave room above.
            .energy = if (energy == 0) 0 else energy -| 2,
            .period = if (now.voiced and energy > 0) 1 else 0,
            .shape = shapeAt(&.{ .{ at[0], wide[0] }, .{ at[1], wide[1] }, .{ at[2], wide[2] }, .{ if (now.voiced) 3400 else 0, 250 }, .{ if (now.voiced) 3750 else 0, 300 } }),
            .lift = lift,
        };
    }
};

/// The word at this place of the lyrics, or of its own if there are none.
fn lyric(recital: ?*const Recital, which: u64) []const Said {
    const r = recital orelse return own_words[@intCast(which % own_words.len)][1];
    return r.soundsOf(r.list()[@intCast(which % r.count)]);
}
/// A letter or digit, or a whole word by its number.
const Spot = union(enum) { letter: u8, word: u64 };
/// What is said at this step of the spelling: the letters of each word in turn, and then
/// the word.
fn spot(recital: ?*const Recital, which: u64) Spot {
    var total: u64 = 0;
    const count: usize = if (recital) |r| r.count else own_words.len;
    for (0..count) |i| total += 1 + if (recital) |r| r.words[i].letters else own_words[i][0].len;
    var left = which % total;
    for (0..count) |i| {
        const n: u64 = if (recital) |r| r.words[i].letters else own_words[i][0].len;
        if (left < n) return .{ .letter = if (recital) |r| r.lettersOf(r.words[i])[@intCast(left)] else own_words[i][0][@intCast(left)] - 'a' };
        if (left == n) return .{ .word = i };
        left -= n + 1;
    }
    unreachable;
}
fn spelling(recital: ?*const Recital, which: u64) []const Said {
    return switch (spot(recital, which)) {
        .letter => |c| if (c < 26) letters[c] else digits[c - 26],
        .word => |i| lyric(recital, i),
    };
}

pub const info = Info{
    .name = "Utterance",
    .what = "Talking toy",
    .words = "speak and spell talking toy lpc speech synth robot voice chip circuit bent letters numbers alphabet lyrics words lofi vocal",
    .side = "Buzz",
    .cv = "Pitch",
    .whole = true,
    .mix = 100,
    .params = &.{
        d.choice("SOURCE", &Source.names, 0),
        d.choice("STEP", &step_names, 1),
        d.choice("PITCH", &.{ "Voice", "Flat" }, 0),
        d.range("NOTE", 28, 76, 48),
        d.range("SHIFT", -24, 24, 0),
        d.curved("SPEED %", 50, 200, 100),
        d.curved("CLOCK %", 60, 160, 100),
        d.knob("LILT", 50),
        d.knob("BEND", 0),
        d.knob("SPEAKER", 60),
        d.tenths("OUT DB", -240, 240, 0),
    },
};

rate: f32,
source: Source = .voice,
beats: f64 = 1,
flat: bool = false,
note: f32 = 48,
shift: f32 = 1,
pace: f32 = 1,
clock: f32 = 1,
lilt: f32 = 0.5,
/// The lyrics of the song, good for this block.
recital: ?*const Recital = null,
/// Recordings of what it says, good for this block.
bank: ?*const Spoken = null,
sum: u64 = 0,
/// The recording being said, how far it is in numbers of the chip, and how many of
/// them a frame takes.
clip: ?Spoken.Clip = null,
at: f64 = 0,
pace_of_clip: f64 = frame,
/// Octaves from the Pitch jack.
cv: f32 = 0,
bend: f32 = 0,
gain: f32 = 1,
speaker: f32 = 0,
/// Keeps what the chip cannot hear out of what it is given.
ear: [2]d.Svf = @splat(.{}),
ear_setup: d.Svf.Setup = .{},
small: [2]d.Svf = @splat(.{}),
small_setups: [2]d.Svf.Setup = @splat(.{}),
/// Where between two numbers the ear and the mouth of the chip are.
ear_phase: f32 = 1,
phase: f32 = 1,
/// What the chip has heard lately, a ring.
heard: [long]f32 = @splat(0),
write: usize = 0,
count: usize = 0,
/// Where the mouth goes from and to, over one frame.
from: Frame = .{},
to: Frame = .{},
k: [order]f32 = @splat(0),
amp: f32 = 0,
period: f32 = 80,
voiced: bool = false,
past: [order]f32 = @splat(0),
since: usize = 0,
/// Numbers that a frame and one of its eight steps last.
lasting: usize = frame,
/// The pitches last heard, to leave out one that stands alone.
recent: [3]u8 = @splat(0),
/// The longest a frame may be for what is said to fit into its step.
fits: usize = std.math.maxInt(usize),
noise: d.Noise = .{},
held: f32 = 0,
phrase: Phrase = .{},
slot: i64 = -1,
/// Beats since the start, counted by itself while the song stands.
own: f64 = 0,
position: f64 = 0,
per: f64 = 0,
playing: bool = false,
pick: d.Noise = .{ .state = 0x2b7e1516 },
buzz: f32 = 0,

pub fn begin(x: *Utterance, p: Reader(info.params), c: *const Clock) void {
    const source: Source = @fromBackingInt(@intCast(p.pick("SOURCE")));
    if (source != x.source) {
        x.source = source;
        x.slot = -1;
        x.phrase = .{};
        x.clip = null;
        x.own = 0;
    }
    x.beats = steps[p.pick("STEP")];
    x.flat = p.pick("PITCH") == 1;
    x.note = p.get("NOTE");
    x.shift = @exp2(p.get("SHIFT") / 12);
    x.pace = p.get("SPEED %") / 100;
    x.clock = p.get("CLOCK %") / 100;
    x.lilt = p.part("LILT");
    x.recital = if (c.recital) |r| if (r.count > 0) r else null else null;
    x.bank = c.spoken;
    // A recording of another text is no longer where it was.
    const sum = if (c.spoken) |b| b.sum else 0;
    if (sum != x.sum) {
        x.sum = sum;
        x.clip = null;
    }
    x.bend = p.part("BEND");
    x.speaker = p.part("SPEAKER");
    // Its own words are loud, and the small speaker overshoots on them. A voice that is
    // said again keeps the level it came with.
    x.gain = d.linear(p.get("OUT DB") - if (source == .voice) 0 else 3 + 5 * x.speaker);
    x.ear_setup = .init(.low, 3600, std.math.sqrt1_2, 0, x.rate);
    // A speaker of two inches in a plastic case.
    x.small_setups = .{ .init(.high, 40 + 360 * x.speaker, 0.8, 0, x.rate), .init(.bell, 2200, 1, 7 * x.speaker, x.rate) };
    x.playing = c.playing;
    x.position = c.position;
    x.per = if (c.playing) c.step else @as(f64, c.tempo) / 60 / c.rate;
}

pub fn init(_: std.mem.Allocator, rate: f32) !Utterance {
    return .{ .rate = rate };
}

pub fn tick(x: *Utterance, in: Pair, side: Pair, cv: f32) Pair {
    var low = in;
    for (&x.ear) |*stage| low = stage.tick(&x.ear_setup, low);
    x.cv = cv;
    // The next word begins with a step of the song.
    if (x.source != .voice) {
        const beat = if (x.playing) x.position else x.own;
        const slot: i64 = @intFromFloat(@floor(beat / x.beats));
        if (slot != x.slot) {
            x.slot = slot;
            x.say(@intCast(@max(0, slot)));
        }
        x.own += x.per;
        x.position += x.per;
    }
    x.ear_phase += speed / x.rate;
    while (x.ear_phase >= 1) {
        x.ear_phase -= 1;
        if (x.clip != null) continue;
        x.heard[x.write] = (low[0] + low[1]) * 0.5;
        x.write = (x.write + 1) % long;
    }
    // The clock of the chip moves the size of its mouth and not its pitch.
    x.phase += speed * x.clock / x.rate;
    while (x.phase >= 1) {
        x.phase -= 1;
        x.buzz = (side[0] + side[1]) * 0.5;
        x.held = x.chip(side[0] != 0 or side[1] != 0);
    }
    // No filter smooths the steps of the chip, which is where its fizz is from.
    var out = both(x.held);
    if (x.speaker > 0) for (&x.small, &x.small_setups) |*stage, *setup| {
        out = stage.tick(setup, out);
    };
    return out * both(x.gain);
}

fn say(x: *Utterance, which: u64) void {
    // Numbers of the chip that one step of the song lasts.
    const room = if (x.per > 0) x.beats / x.per / x.rate * speed else 0;
    // It begins now, and not when the frame before is over.
    x.count = 0;
    const what: Spot = switch (x.source) {
        .alphabet => .{ .letter = @intCast(which % 26) },
        .numbers => .{ .letter = @intCast(26 + which % 10) },
        .random => .{ .letter = @intCast(x.roll(26)) },
        .words => .{ .word = which },
        .spell => spot(x.recital, which),
        .voice => unreachable,
    };
    if (x.bank) |b| if (what == .letter or b.words.len > 0) {
        const clip = switch (what) {
            .letter => |c| b.letters[c],
            .word => |i| b.words[@intCast(i % b.words.len)],
        };
        x.clip = clip;
        x.at = 0;
        // A word that is longer than its step is said faster, and not cut off.
        const length: f64 = @floatFromInt(clip.len / 3);
        x.pace_of_clip = frame * @max(x.pace, if (room > 0) length / @max(1, room - frame) else 0);
        return;
    };
    x.clip = null;
    x.phrase = .of(switch (what) {
        .letter => |c| if (c < 26) letters[c] else digits[c - 26],
        .word => |i| lyric(x.recital, i),
    });
    const each = room * x.clock / @as(f64, @floatFromInt(@max(1, x.phrase.total + 1)));
    x.fits = if (each >= 8 and each < 1e9) @intFromFloat(each) else if (each > 0 and each < 8) 8 else std.math.maxInt(usize);
}

/// The next frame of the recording that is being said.
fn replay(x: *Utterance, clip: Spoken.Clip) Frame {
    const b = x.bank orelse return .{};
    const length = clip.len / 3;
    if (x.at >= @as(f64, @floatFromInt(length))) return .{};
    // The ear gets the stretch around this place, the way it would have heard it.
    const middle: i64 = @intFromFloat(x.at);
    for (&x.heard, 0..) |*v, i| {
        const at = middle + @as(i64, @intCast(i)) - (long - look / 2);
        v.* = if (at < 0 or at >= length) 0 else @as(f32, @floatFromInt(b.low[clip.from / 3 + @as(usize, @intCast(at))])) / 32768;
    }
    x.write = 0;
    x.at += x.pace_of_clip;
    var out = x.steady(x.listen());
    // The toy holds its note, and LILT takes from the recording how it rises and falls.
    if (out.period != 0) out.lift = x.lilt * 24 * std.math.log2(usual_period / @as(f32, @floatFromInt(out.period)));
    return out;
}

fn roll(x: *Utterance, of: u32) u32 {
    return @min(of - 1, @as(u32, @intFromFloat((x.pick.next() * 0.5 + 0.5) * @as(f32, @floatFromInt(of)))));
}

/// One number of the chip.
fn chip(x: *Utterance, sided: bool) f32 {
    if (x.count == 0 or x.count >= x.lasting) {
        x.count = 0;
        x.from = x.to;
        // A frame at a slower pace lasts longer, and the pitch stays.
        // What is heard keeps its time. The table is stretched by making frames longer.
        const heard = x.source == .voice or x.clip != null;
        const usual: usize = @intFromFloat(@round(frame * x.clock / if (heard) 1 else x.pace));
        x.lasting = @max(8, if (heard) usual else @min(usual, x.fits));
        var new = if (x.source == .voice) x.steady(x.listen()) else if (x.clip) |clip| x.replay(clip) else x.phrase.next(x.lilt);
        x.alter(&new);
        x.to = new;
    }
    const eighth = @max(1, x.lasting / 8);
    if (x.count % eighth == 0) x.glideTo(@min(1, @as(f32, @floatFromInt(x.count + eighth)) / @as(f32, @floatFromInt(x.lasting))));
    x.count += 1;
    // What drives the mouth.
    var left: f32 = 1;
    for (x.k) |k| left *= 1 - k * k;
    const rest = x.amp * @sqrt(left);
    var drive: f32 = 0;
    if (x.voiced) {
        const period = if (x.cv == 0) x.period else @max(4, x.period * @exp2(-std.math.clamp(x.cv, -4, 4)));
        x.since += 1;
        if (@as(f32, @floatFromInt(x.since)) >= period) x.since = 0;
        drive = if (sided)
            x.buzz * 3 * rest
        else if (x.since < chirp.len)
            chirp[x.since] * rest * @sqrt(period / chirp_power)
        else
            0;
    } else drive = if (x.noise.next() < 0) -rest else rest;
    var u = drive;
    var i: usize = order;
    while (i > 0) {
        i -= 1;
        u -= x.k[i] * x.past[i];
        if (i + 1 < order) x.past[i + 1] = x.past[i] + x.k[i] * u;
    }
    x.past[0] = u;
    if (!(@abs(u) < 100)) {
        x.past = @splat(0);
        u = 0;
    }
    // Ten bits to the speaker.
    return std.math.clamp(@round(u * 512), -512, 511) / 512;
}

/// Between the last frame and the new one, in eight steps.
fn glideTo(x: *Utterance, share: f32) void {
    // Across a change from voice to hiss nothing glides.
    const jumps = (x.from.period == 0) != (x.to.period == 0) or x.from.energy == 0;
    const t: f32 = if (jumps) 1 else share;
    for (&x.k, x.from.shape, x.to.shape) |*k, a, b| k.* = a + (b - a) * t;
    x.amp = loud(x.from.energy) + (loud(x.to.energy) - loud(x.from.energy)) * t;
    x.voiced = x.to.period != 0;
    if (!x.voiced) return;
    const flat = speed * x.clock / (440 * @exp2((x.note - 69) / 12));
    const own: f32 = if (x.source != .voice)
        flat * @exp2(-(x.from.lift + (x.to.lift - x.from.lift) * t) / 12)
    else if (x.flat)
        flat
    else blk: {
        const a: f32 = @floatFromInt(if (x.from.period == 0) x.to.period else x.from.period);
        break :blk (a + (@as(f32, @floatFromInt(x.to.period)) - a) * t) * x.clock;
    };
    x.period = @max(4, own / x.shift);
}

/// Rounds what is kept, as the chip does, and bends it if somebody has soldered wires to
/// it.
fn alter(x: *Utterance, a: *Frame) void {
    for (&a.shape, 0..) |*k, i| k.* = if (a.period == 0 and i >= 4) 0 else rounded(k.*, i);
    if (x.bend == 0 or x.pick.next() * 0.5 + 0.5 >= x.bend) return;
    switch (x.roll(4)) {
        // A wrong number in the shape of the mouth.
        0, 1 => a.shape[x.roll(order)] = rounded(x.pick.next() * 0.95, 0),
        // The frame before comes again.
        2 => a.* = x.from,
        // The voice turns into hiss, or the other way round.
        else => a.period = if (a.period == 0) tuned(shortest + (x.pick.next() * 0.5 + 0.5) * 100) else 0,
    }
}

/// Of the last three pitches the one in the middle, so that a single wrong one is not
/// heard.
fn steady(x: *Utterance, heard: Frame) Frame {
    x.recent = .{ x.recent[1], x.recent[2], heard.period };
    const a, const b, const c = x.recent;
    var out = heard;
    if (a != 0 and b != 0 and c != 0) out.period = @max(@min(a, b), @min(@max(a, b), c));
    return out;
}
/// What is kept of the last stretch of a voice.
fn listen(x: *const Utterance) Frame {
    var all: [long]f32 = undefined;
    for (&all, 0..) |*a, i| a.* = x.heard[(x.write + i) % long];
    const tail = all[long - look ..];
    var w_: [look]f32 = undefined;
    var power: f32 = 0;
    for (tail) |a| power += a * a;
    for (&w_, 0..) |*a, i| {
        const window = 0.54 - 0.46 * @cos(std.math.tau * @as(f32, @floatFromInt(i)) / (look - 1));
        const before = all[long - look + i - 1];
        // The cords give less of the highs, and that is not the mouth's doing.
        a.* = (tail[i] - 0.9 * before) * window;
    }
    var like: [order + 1]f64 = undefined;
    for (&like, 0..) |*a, lag| {
        var sum: f64 = 0;
        for (w_[lag..], w_[0 .. look - lag]) |p, q| sum += @as(f64, p) * q;
        a.* = sum;
    }
    like[0] *= 1.0001;
    const rms = @sqrt(power / look);
    var out = Frame{ .energy = loudness(rms) };
    if (out.energy == 0) return out;
    out.shape = shapeOf(&like);
    // The pitch is where the sound is most like itself a little later.
    const span = long - longest;
    var scores: [longest + 1]f32 = @splat(0);
    var best: f32 = 0;
    for (shortest..longest + 1) |lag| {
        var sum: f32 = 0;
        var one: f32 = 0;
        var two: f32 = 0;
        for (all[long - span ..], all[long - span - lag ..][0..span]) |p, q| {
            sum += p * q;
            one += p * p;
            two += q * q;
        }
        scores[lag] = sum / @sqrt(@max(1e-12, one * two));
        best = @max(best, scores[lag]);
    }
    if (best < 0.4) return out;
    // The first peak that is nearly as good, so that no octave below is taken.
    var lag: usize = shortest;
    while (lag < longest and !(scores[lag] > 0.85 * best and scores[lag] >= scores[lag + 1])) lag += 1;
    out.period = tuned(@floatFromInt(lag));
    return out;
}

test "it spells each word and then says it, and a long word fits its step" {
    var r: Recital = .{};
    r.read("cab, extraordinarily");
    for ([_]u8{ 2, 0, 1 }, 0..) |c, i| try std.testing.expectEqualSlices(Said, letters[c], spelling(&r, i));
    try std.testing.expectEqualSlices(Said, r.soundsOf(r.list()[0]), spelling(&r, 3));
    try std.testing.expectEqualSlices(Said, letters[4], spelling(&r, 4));
    // After the last word it begins again.
    try std.testing.expectEqualSlices(Said, letters[2], spelling(&r, 4 + 1 + r.words[1].letters));
    try std.testing.expectEqualSlices(Said, own_words[0][1], lyric(null, own_words.len));
    var x = try Utterance.init(std.testing.allocator, 48000);
    x.source = .words;
    x.recital = &r;
    // An eighth note at 240 beats a minute is 125 ms, which is five frames.
    x.beats = 0.5;
    x.per = 240.0 / 60.0 / 48000.0;
    x.say(1);
    try std.testing.expect(x.phrase.total > 20);
    try std.testing.expect((x.phrase.total + 1) * x.fits <= 1000);
}
