//! Narrator: says the lyrics of the song in a clear voice, a word or a line at each step.
//! The speech is made ahead of time by our own voice, see src/words/voice.zig and
//! src/app/narrate.zig, and played from memory here. Its voice joins whatever comes in.
const std = @import("std");
const Spoken = @import("words").Spoken;
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Narrator = @This();

const step_names = [_][]const u8{ "1/4", "1/2", "1/1", "2/1", "4/1" };
/// In beats.
const steps = [step_names.len]f64{ 1, 2, 4, 8, 16 };

pub const info = Info{
    .name = "Narrator",
    .what = "Spoken voice",
    .words = "tts text to speech talk say spoken word lyrics vocal voice announcer mc",
    .cv = "Pitch",
    .whole = true,
    .params = &.{
        d.choice("SAY", &.{ "Words", "Lines" }, 1),
        d.choice("STEP", &step_names, 2),
        d.range("SHIFT", -12, 12, 0),
        d.tenths("OUT DB", -240, 240, 0),
    },
};

rate: f32,
lines: bool = true,
beats: f64 = 4,
speed: f32 = 1,
gain: f32 = 1,
/// Good for this block.
bank: ?*const Spoken = null,
sum: u64 = 0,
/// What is being said, and how far it is.
clip: Spoken.Clip = .{},
at: f64 = 0,
slot: i64 = -1,
index: u64 = 0,
own: f64 = 0,
position: f64 = 0,
per: f64 = 0,
playing: bool = false,

pub fn init(_: std.mem.Allocator, rate: f32) !Narrator {
    return .{ .rate = rate };
}

pub fn begin(x: *Narrator, p: Reader(info.params), c: *const Clock) void {
    const lines = p.pick("SAY") == 1;
    x.beats = steps[p.pick("STEP")];
    x.speed = @exp2(p.get("SHIFT") / 12);
    x.gain = d.linear(p.get("OUT DB"));
    x.bank = c.spoken;
    const sum = if (c.spoken) |b| b.sum else 0;
    // Another text, or another way to say it, starts over.
    if (sum != x.sum or lines != x.lines) {
        x.sum = sum;
        x.lines = lines;
        x.clip = .{};
        x.slot = -1;
    }
    if (c.playing != x.playing) x.own = 0;
    x.playing = c.playing;
    x.position = c.position;
    x.per = if (c.playing) c.step else @as(f64, c.tempo) / 60 / c.rate;
}

pub fn tick(x: *Narrator, in: Pair, _: Pair, cv: f32) Pair {
    return in + both(x.voice(cv) * x.gain);
}
fn voice(x: *Narrator, cv: f32) f32 {
    const bank = x.bank orelse return 0;
    const list = if (x.lines) bank.lines else bank.words;
    if (list.len == 0) return 0;
    const beat = if (x.playing) x.position else x.own;
    x.own += x.per;
    x.position += x.per;
    const slot: i64 = @intFromFloat(@floor(beat / x.beats));
    const follows = slot == x.slot + 1 and x.slot >= 0;
    if (slot != x.slot) {
        x.slot = slot;
        // What is longer than its step is said to its end, and the next one waits.
        if (!follows or x.at >= @as(f64, @floatFromInt(x.clip.len))) {
            x.index = if (follows and x.clip.len > 0) x.index + 1 else @intCast(@max(0, slot));
            x.clip = list[@intCast(x.index % list.len)];
            x.at = 0;
        }
    }
    if (x.at >= @as(f64, @floatFromInt(x.clip.len))) return 0;
    const i: usize = @intFromFloat(x.at);
    const t: f32 = @floatCast(x.at - @floor(x.at));
    var near: [4]f32 = undefined;
    for (&near, 0..) |*v, k| {
        const at = @min(x.clip.len - 1, (i + k) -| 1);
        v.* = @as(f32, @floatFromInt(bank.samples[x.clip.from + at])) / 32768;
    }
    const a, const b, const c, const e = near;
    const y = b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - e + t * (3 * (b - c) + e - a)));
    x.at += @as(f64, Spoken.rate) / x.rate * x.speed * @exp2(std.math.clamp(cv, -2, 2));
    return y;
}
