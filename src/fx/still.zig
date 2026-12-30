//! Still Water: takes care of a voice, so that it lies calm in a song. A hand on the
//! fader keeps it at one level, sharp consonants are held back in the highs only, breaths
//! are turned down, and the wind of a P is taken out of the bass. What is loud is always
//! compared with how loud this voice usually is, so it works at any level.
const std = @import("std");
const d = @import("dsp.zig");
const syrinx = @import("syrinx.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Still = @This();
const flat = std.math.sqrt1_2;

pub const info = Info{
    .name = "Still Water",
    .what = "Voice care",
    .words = "vocal rider de-esser deesser sibilance breath plosive pop level leveler leveller channel strip air presence voice podcast speech cleaner",
    .env = "Gain",
    .mix = 100,
    .params = &.{
        d.knob("RIDE", 60),
        d.range("GOAL DB", -36, -6, -18),
        d.knob("ESSES", 50),
        d.curved("ESS HZ", 2500, 12000, 5500),
        d.knob("BREATHS", 40),
        d.knob("POPS", 50),
        d.curved("LOW CUT", 20, 300, 70),
        d.tenths("MUD DB", -120, 0, -20),
        d.tenths("NEAR DB", 0, 120, 15),
        d.tenths("AIR DB", 0, 120, 20),
        d.choice("HEAR", &.{ "Voice", "Taken away" }, 0),
        d.tenths("OUT DB", -240, 240, 0),
    },
};
/// It looks so many seconds ahead.
const ahead = 0.012;
/// Frames between two decisions.
const pace = 16;

rate: f32,
past: d.Line,
late: u32,
ear: syrinx.Ear,
low: d.Svf = .{},
low_setup: d.Svf.Setup,
high: [2]d.Svf = @splat(.{}),
high_setup: d.Svf.Setup = .{},
/// Powers: all of it, the bass, the highs, and all of it over a longer time.
all: f32 = 0,
bass: f32 = 0,
highs: f32 = 0,
long: f32 = 0,
fast: f32,
let: f32,
wide: f32,
/// How loud this voice usually is, as a power.
usual: f32 = 0,
unsung: f32 = 0,
count: usize = 0,
ride: f32 = 0,
/// Gains on their way: of all, of the highs, of the bass.
goal: [3]f32 = @splat(1),
now: [3]f32 = @splat(1),
down: [3]f32,
up: [3]f32,
cut: [2]d.Svf = @splat(.{}),
cut_setup: d.Svf.Setup = .{},
/// What holds back the highs and the bass, for the gains that are written beside them.
shelves: [2]d.Svf = @splat(.{}),
shelf_setups: [2]d.Svf.Setup = @splat(.{}),
shelf_at: [2]f32 = @splat(0),
corner: f32 = 5000,
tone: [3]d.Svf = @splat(.{}),
tone_setups: [3]d.Svf.Setup = @splat(.{}),
amount: [4]f32 = @splat(0),
target: f32 = -18,
taken: bool = false,
gain: f32 = 1,
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Still {
    return .{
        .rate = rate,
        .past = try .init(alloc, ahead * rate + 4),
        .late = lateBy(rate),
        .ear = .init(rate, 70),
        .low_setup = .init(.low, 110, flat, 0, rate),
        .fast = d.reach(1.5, rate),
        .let = d.reach(18, rate),
        .wide = d.reach(120, rate),
        .down = .{ d.reach(6, rate), d.reach(1.5, rate), d.reach(2, rate) },
        .up = .{ d.reach(25, rate), d.reach(30, rate), d.reach(40, rate) },
    };
}
pub fn deinit(s: *Still, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
fn lateBy(rate: f32) u32 {
    return @intFromFloat(@round(ahead * rate));
}
pub fn behind(_: Reader(info.params), rate: f32) u32 {
    return lateBy(rate);
}
pub fn dry(s: *const Still, _: Pair) Pair {
    return s.past.tap(s.late);
}
pub fn begin(s: *Still, p: Reader(info.params), c: *const Clock) void {
    s.amount = .{ p.part("RIDE"), p.part("ESSES"), p.part("BREATHS"), p.part("POPS") };
    s.target = p.get("GOAL DB");
    const hz = @min(p.get("ESS HZ"), 0.4 * c.rate);
    s.high_setup = .init(.high, hz, flat, 0, c.rate);
    if (s.corner != 0.75 * hz) s.shelf_at = @splat(1);
    s.corner = 0.75 * hz;
    s.cut_setup = .init(.high, p.get("LOW CUT"), flat, 0, c.rate);
    s.tone_setups = .{ .init(.bell, 320, 0.8, p.get("MUD DB"), c.rate), .init(.bell, 3600, 0.7, p.get("NEAR DB"), c.rate), .init(.high_shelf, 9500, flat, p.get("AIR DB"), c.rate) };
    s.taken = p.on("HEAR");
    s.gain = p.gain("OUT DB");
    if (s.usual == 0) s.usual = @exp(s.target * (std.math.ln10 / 10.0));
}
fn decide(s: *Still) void {
    const time = pace / s.rate;
    const sung = s.ear.hz > 0;
    s.unsung = if (sung) 0 else s.unsung + time;
    const there = s.long > 1e-6;
    if (sung and there) {
        // Quickly at first, and then as a memory of some seconds.
        s.usual += (s.long - s.usual) * (1 - @exp(-time / 1.2));
        const want = std.math.clamp(s.target - 10 * @log10(s.long), -12, 12);
        s.ride += (want - s.ride) * (1 - @exp(-time / @as(f32, if (want < s.ride) 0.15 else 0.4)));
    }
    const near = s.all / s.usual;
    // Sharp ones are mostly highs, and not much softer than the voice.
    const sharp = std.math.clamp((s.highs / (s.all + 1e-9) - 0.25) / 0.35, 0, 1) * std.math.clamp((near - 0.01) / 0.04, 0, 1);
    // A breath has no pitch, is much softer, and lasts longer than a consonant.
    const airy = std.math.clamp((s.unsung - 0.04) / 0.05, 0, 1) * std.math.clamp((0.1 - near) / 0.05, 0, 1) * (1 - sharp * 0.5);
    const wind = std.math.clamp((s.bass / s.usual - 1.6) / 3, 0, 1) * std.math.clamp((s.bass / (s.all + 1e-9) - 0.5) / 0.25, 0, 1);
    s.goal = .{ d.linear(s.ride * s.amount[0] - 24 * airy * s.amount[2]), d.linear(-20 * sharp * s.amount[1]), d.linear(-36 * wind * s.amount[3]) };
}
pub fn tick(s: *Still, in: Pair, _: Pair, _: f32) Pair {
    s.past.push(in);
    const mono = 0.5 * (in[0] + in[1]);
    _ = s.ear.push(mono);
    const bass = s.low.tick(&s.low_setup, both(mono))[0];
    var high = both(mono);
    for (&s.high) |*f| high = f.tick(&s.high_setup, high);
    for ([_]*f32{ &s.all, &s.bass, &s.highs }, [_]f32{ mono, bass, high[0] }) |to, x| {
        const power = x * x;
        to.* += (power - to.*) * if (power > to.*) s.fast else s.let;
    }
    s.long += (mono * mono - s.long) * s.wide;
    s.count += 1;
    if (s.count >= pace) {
        s.count = 0;
        s.decide();
        for (&s.shelf_setups, &s.shelf_at, s.now[1..], [_]d.Svf.Kind{ .high_shelf, .low_shelf }, [_]f32{ s.corner, 140 }) |*setup, *at, gain, kind, hz| {
            const db = d.decibels(gain);
            if (@abs(db - at.*) < 0.05) continue;
            at.* = db;
            setup.* = .init(kind, hz, flat, db, s.rate);
        }
    }
    for (&s.now, s.goal, s.down, s.up) |*x, goal, down, up| x.* += (goal - x.*) * if (goal < x.*) down else up;
    s.env = d.decibels(s.now[0]) / 12;
    const x = s.past.tap(s.late);
    var y = x;
    for (&s.shelves, &s.shelf_setups) |*f, *setup| y = f.tick(setup, y);
    y *= both(s.now[0]);
    if (s.taken) return (x - y) * both(s.gain);
    for (&s.cut) |*f| y = f.tick(&s.cut_setup, y);
    for (&s.tone, &s.tone_setups) |*f, *setup| y = f.tick(setup, y);
    return y * both(s.gain);
}
