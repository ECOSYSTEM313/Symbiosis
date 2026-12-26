//! Cobweb: strings that nobody plucks. They hang on one bridge with the sound that
//! comes in, tuned to a scale, and those that find their own tone in it begin to
//! sing, as in a sitar or in a piano with its pedal down. What one string gives to
//! the bridge the others take from it, so nothing is made from nothing. **BUZZ**
//! lets them rattle on a bridge that is nearly flat.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Cobweb = @This();

pub const most = 16;
const lowest = 27.0;
const Tuning = struct { name: []const u8, steps: []const u8 };
const tunings = [_]Tuning{
    .{ .name = "Major", .steps = &.{ 0, 2, 4, 5, 7, 9, 11 } },
    .{ .name = "Minor", .steps = &.{ 0, 2, 3, 5, 7, 8, 10 } },
    .{ .name = "Dorian", .steps = &.{ 0, 2, 3, 5, 7, 9, 10 } },
    .{ .name = "Bhairav", .steps = &.{ 0, 1, 4, 5, 7, 8, 11 } },
    .{ .name = "Pentatonic", .steps = &.{ 0, 2, 4, 7, 9 } },
    .{ .name = "Minor five", .steps = &.{ 0, 3, 5, 7, 10 } },
    .{ .name = "Major chord", .steps = &.{ 0, 4, 7 } },
    .{ .name = "Minor chord", .steps = &.{ 0, 3, 7 } },
    .{ .name = "Fifths", .steps = &.{ 0, 7 } },
    .{ .name = "Octaves", .steps = &.{0} },
    .{ .name = "Chromatic", .steps = &.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } },
};
const tuning_names = blk: {
    var a: [tunings.len][]const u8 = undefined;
    for (&a, tunings) |*n, t| n.* = t.name;
    break :blk a;
};
pub const info = d.Info{ .name = "Cobweb", .what = "Singing strings", .words = "sympathetic resonance strings sitar tanpura piano pedal resonator physical modeling drone harp", .cv = "Damper", .mix = 35, .params = &.{
    d.choice("NOTE", &.{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }, 0), d.range("OCTAVE", 1, 5, 3),
    d.choice("TUNING", &tuning_names, 1),                                                       d.range("STRINGS", 1, most, 12),
    d.range("CENTS", -100, 100, 0),                                                             d.curved("RING MS", 100, 30000, 5000),
    d.knob("DAMP", 35),                                                                         d.knob("BRIDGE", 40),
    d.knob("BUZZ", 0),                                                                          d.knob("LOOSE", 20),
    d.curved("LOW CUT", 20, 1000, 60),                                                          d.knob("WIDTH", 70),
    d.tenths("DRIVE DB", -240, 240, 0),
} };

const String = struct {
    line: []f32,
    at: usize = 0,
    low: f32 = 0,
    delay: f32 = 100,
    keep: f32 = 0,
    lets: f32 = 1,
    sides: Pair = both(1),
};
strings: [most]String,
all: []f32,
count: usize = 0,
/// What the lengths were made for.
made: [7]f32 = @splat(-1),
share: f32 = 0,
buzz: f32 = 0,
drive: f32 = 1,
cut: d.Svf = .{},
cut_setup: d.Svf.Setup = .{},

pub fn init(alloc: std.mem.Allocator, rate: f32) !Cobweb {
    const n = try std.math.ceilPowerOfTwo(usize, @intFromFloat(@ceil(rate / lowest) + 8));
    const all = try alloc.alloc(f32, n * most);
    @memset(all, 0);
    var s = Cobweb{ .strings = undefined, .all = all };
    for (&s.strings, 0..) |*x, i| x.* = .{ .line = all[i * n ..][0..n] };
    return s;
}
pub fn deinit(s: *Cobweb, alloc: std.mem.Allocator) void {
    alloc.free(s.all);
}
/// The pitch of a string, in half steps above the root.
pub fn steps(tuning: usize, i: usize) f32 {
    const t = tunings[tuning].steps;
    return @floatFromInt(@as(usize, t[i % t.len]) + 12 * (i / t.len));
}
pub fn begin(s: *Cobweb, p: Reader(info.params), c: *const Clock) void {
    const count = p.pick("STRINGS");
    const want = [7]f32{ p.get("NOTE") + 12 * (p.get("OCTAVE") + 1) + p.get("CENTS") / 100, p.get("TUNING"), @floatFromInt(count), p.get("RING MS"), p.get("DAMP"), p.get("LOOSE"), p.get("WIDTH") };
    const wide = p.part("WIDTH");
    if (!std.mem.eql(f32, &want, &s.made)) {
        s.made = want;
        for (s.strings[0..count], 0..) |*x, i| {
            // None of them is quite in tune, and each is off by its own share.
            const golden = @as(f32, @floatFromInt(i + 1)) * 0.618034;
            const off = 2 * (golden - @floor(golden)) - 1;
            const note = want[0] + steps(p.pick("TUNING"), i) + off * p.part("LOOSE") * 0.25;
            const hz = std.math.clamp(440 * @exp2((note - 69) / 12), lowest, 0.2 * c.rate);
            const w = std.math.tau * hz / c.rate;
            // The treble goes sooner, by the same per second on every string.
            const extra = 0.5 * std.math.pow(f32, 160, p.part("DAMP")) / hz;
            const reference = std.math.tau * 3000 / c.rate;
            const q = 2 * extra / (reference * reference);
            x.keep = @min(0.9, (1 + 2 * q - @sqrt(1 + 4 * q)) / (2 * q));
            const here = (1 - x.keep) / @sqrt(1 - 2 * x.keep * @cos(w) + x.keep * x.keep);
            const goal = @exp(-6.9078 / (hz * p.get("RING MS") / 1000));
            x.lets = @min(0.99999, goal / here);
            const late = std.math.atan2(x.keep * @sin(w), 1 - x.keep * @cos(w)) / w;
            x.delay = std.math.clamp(c.rate / hz - late, 3, @as(f32, @floatFromInt(x.line.len - 6)));
            const pan = wide * if (count == 1) 0 else 2 * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1)) - 1;
            x.sides = .{ @min(1, 1 - pan), @min(1, 1 + pan) };
        }
        for (s.strings[count..]) |*x| @memset(x.line, 0);
        s.count = count;
    }
    // All of them together never take more from the bridge than there is.
    const bridge = p.part("BRIDGE");
    s.share = 0.12 * bridge * bridge / @sqrt(@as(f32, @floatFromInt(@max(1, count))));
    s.buzz = p.part("BUZZ");
    s.drive = p.gain("DRIVE DB");
    s.cut_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
}
fn read(x: *const String, frames: f32) f32 {
    const mask = x.line.len - 1;
    const whole: usize = @intFromFloat(frames);
    const t = frames - @floor(frames);
    const a = x.line[(x.at -% whole +% 1) & mask];
    const b = x.line[(x.at -% whole) & mask];
    const c = x.line[(x.at -% whole -% 1) & mask];
    const e = x.line[(x.at -% whole -% 2) & mask];
    // The curve through all four, which leaves the treble alone where it can.
    return a * (-t * (t - 1) * (t - 2) / 6) + b * ((t + 1) * (t - 1) * (t - 2) / 2) + c * (-(t + 1) * t * (t - 2) / 2) + e * ((t + 1) * t * (t - 1) / 6);
}
pub fn tick(s: *Cobweb, in: Pair, _: Pair, cv: f32) Pair {
    const x = s.cut.tick(&s.cut_setup, in * both(s.drive));
    const push = (x[0] + x[1]) * 0.5;
    const pressed = 1 - 0.03 * std.math.clamp(cv, 0, 1);
    var out = both(0);
    var sum: f32 = 0;
    var arrive: [most]f32 = undefined;
    for (s.strings[0..s.count], arrive[0..s.count]) |*g, *w| {
        // A string that swings up lies on the flat bridge and is shorter for a
        // moment.
        const lies = if (s.buzz > 0) 1 - 0.05 * s.buzz * std.math.clamp(8 * g.low, 0, 1) else 1;
        const y = read(g, @max(2, g.delay * lies));
        g.low = g.low * g.keep + y * (1 - g.keep);
        w.* = g.low * g.lets * pressed;
        sum += w.*;
        out += g.sides * both(w.*);
    }
    // The bridge gives way to all of them at once.
    const moves = s.share * sum - 0.05 * push;
    for (s.strings[0..s.count], arrive[0..s.count]) |*g, w| {
        g.at = (g.at + 1) & (g.line.len - 1);
        g.line[g.at] = std.math.clamp(w - moves, -8, 8);
    }
    return out;
}
