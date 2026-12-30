//! Nightingale: sings a voice in tune. Every pulse of the voice is moved by itself to the
//! nearest note that is allowed: those of a scale, of the key or the chords of the song,
//! or the one that comes in by cable. At once it is the hard effect, and slowly nobody
//! notices. The throat stays as it is, or gets another size.
const std = @import("std");
const d = @import("dsp.zig");
const syrinx = @import("syrinx.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Nightingale = @This();

pub const info = Info{
    .name = "Nightingale",
    .what = "Voice tuning",
    .words = "autotune auto-tune auto tune pitch correction vocal voice singer formant hard tune robot scale vibrato melodyne gender octave",
    .cv = "Note",
    .whole = true,
    .env = "Pitch",
    .mix = 100,
    .params = &.{
        d.choice("FOLLOW", &(syrinx.Follow.names ++ [_][]const u8{"Note jack"}), 0),
        d.choice("KEY", &syrinx.key_names, 0),
        d.choice("SCALE", &syrinx.scale_names, 0),
        d.knob("AMOUNT", 100),
        d.range("GLIDE MS", 0, 400, 25),
        d.knob("HUMAN", 30),
        d.range("SHIFT", -24, 24, 0),
        d.range("CENTS", -100, 100, 0),
        d.tenths("THROAT", -120, 120, 0),
        d.knob("VIBRATO", 0),
        .{ .name = "VIB HZ", .min = 200, .max = 900, .initial = 550, .log = true, .digits = 2 },
        d.knob("BREATH", 100),
        .{ .name = "RANGE", .max = syrinx.range_names.len - 1, .initial = 1, .labels = &syrinx.range_names, .fixed = true },
        d.tenths("OUT DB", -240, 240, 0),
    },
};
throat: syrinx.Throat,
singer: syrinx.Singer = .{},
notes: syrinx.Notes = .{},
/// The jack says what is sung.
led: bool = false,
cv: f32 = 0,
amount: f32 = 1,
glide: f32 = 0,
human: f32 = 0,
up: f32 = 0,
vibrato: f32 = 0,
speed: f32 = 5.5,
gain: f32 = 1,
/// The note that is sung now, how long that has been so, and the seconds without any.
key: ?i32 = null,
since: f32 = 0,
rested: f32 = 1,
/// The middle that the voice swings around, and how far it is moved by now.
around: f32 = 0,
moved: f32 = 0,
wave: f32 = 0,
/// The note that comes out, in octaves from middle C.
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Nightingale {
    return .{ .throat = try .init(alloc, rate) };
}
pub fn deinit(s: *Nightingale, alloc: std.mem.Allocator) void {
    s.throat.deinit(alloc);
}
pub fn behind(p: Reader(info.params), rate: f32) u32 {
    return syrinx.Throat.lateBy(p.pick("RANGE"), rate);
}
pub fn dry(s: *const Nightingale, _: Pair) Pair {
    return s.throat.plain();
}
pub fn begin(s: *Nightingale, p: Reader(info.params), c: *const Clock) void {
    if (s.throat.listen(p.pick("RANGE"))) {
        s.singer = .{};
        s.key = null;
    }
    const follow = p.pick("FOLLOW");
    s.led = follow == syrinx.Follow.names.len and c.driven;
    s.notes = .of(@fromBackingInt(@intCast(if (follow == syrinx.Follow.names.len) 0 else follow)), p.pick("KEY"), p.pick("SCALE"), c);
    s.amount = p.part("AMOUNT");
    s.glide = p.get("GLIDE MS") * 0.001;
    s.human = p.part("HUMAN");
    s.up = p.get("SHIFT") + p.get("CENTS") / 100;
    s.vibrato = p.part("VIBRATO");
    s.speed = p.get("VIB HZ");
    s.singer.size = @exp2(p.get("THROAT") / 12);
    s.singer.breath = p.part("BREATH");
    s.gain = p.gain("OUT DB");
}
fn decide(s: *Nightingale, m: *syrinx.Mark) void {
    const time = m.gap / s.throat.rate;
    if (m.hz == 0) {
        s.rested += time;
        if (s.rested > 0.06) s.key = null;
        return;
    }
    const sung = m.pitch();
    if (s.key == null or @abs(sung - s.around) > 1.2) {
        s.around = sung;
        if (s.key == null) s.moved = 0;
    }
    s.around += (sung - s.around) * (1 - @exp(-time / 0.12));
    const was = s.key;
    const goal = if (s.led) 60 + 12 * s.cv else blk: {
        s.key = s.notes.nearest(sung, s.key);
        break :blk s.notes.pitch(s.key.?);
    };
    if (s.led) s.key = @intFromFloat(@round(std.math.clamp(goal, 0, 127)));
    if (was != s.key) s.since = 0 else s.since += time;
    // A held note keeps its own swing around the middle, as far as it may.
    const free = s.human * std.math.clamp((s.since - 0.08) / 0.12, 0, 1);
    const wish = (goal - sung + (sung - s.around) * free) * s.amount;
    s.moved = if (was == null and s.glide < 0.004) wish else s.moved + (wish - s.moved) * (if (s.glide < 0.001) 1 else 1 - @exp(-time / s.glide));
    s.rested = 0;
    s.wave += s.speed * time;
    s.wave -= @floor(s.wave);
    const swing = @sin(std.math.tau * s.wave) * s.vibrato * std.math.clamp((s.since - 0.15) / 0.3, 0, 1);
    m.bend[0] = s.moved + s.up + swing;
    s.env = (sung + m.bend[0] - 60) / 12;
}
pub fn tick(s: *Nightingale, x: Pair, _: Pair, cv: f32) Pair {
    s.cv = cv;
    s.throat.push(x);
    while (s.throat.next()) |m| s.decide(m);
    return s.singer.tick(&s.throat, 0) * both(s.gain);
}
