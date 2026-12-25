//! Lodestone: a tape machine. The tape keeps what magnetizes it as iron does, late and
//! only up to a point. The faster it runs, the finer it can draw: a head has a gap, the
//! tape has a thickness, and there is a little air between them. Nothing that turns
//! does so evenly, and what is old has holes.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;
const Tape = @This();

twice: d.Twice = .{},
past: d.Line,
line: d.Line,
oxide: studio.Oxide = .{},
setup: studio.Oxide.Setup = .{},
/// The settings that all of this was worked out for.
known: [6]f32 = @splat(std.math.nan(f32)),
/// What the head hears: the taps of a filter that is the same in both directions, from
/// its middle to its end, where they are now and where they go.
taps: [half]f32 = @splat(0),
goal: [half]f32 = @splat(0),
heard: [2 * wide]Pair = @splat(both(0)),
at: usize = 0,
bump: d.Svf = .{},
bump_setup: d.Svf.Setup = .{},
erased: d.Svf = .{},
erased_setup: d.Svf.Setup = .{},
wow: f32 = 0,
flutter: f32 = 0,
phases: [3]f64 = .{ 0, 0.3, 0.7 },
steps: [3]f64 = @splat(0),
/// Chance, smoothed twice so that it only drifts.
stray: [2]f32 = @splat(0),
scrape: [2]f32 = @splat(0),
base: f32 = 0,
rate: f32 = 48000,
age: f32 = 0,
hole: f32 = 0,
hole_to: f32 = 0,
hole_left: usize = 0,
dull: Pair = both(0),
/// What stays on the tape without moving, which a head does not hear.
steady: Pair = both(0),
creep: f32 = 0,
hiss: f32 = 0,
air: d.Svf = .{},
air_setup: d.Svf.Setup = .{},
out: f32 = 1,
noise: d.Noise = .{ .state = 0x7a9e13 },
const half = 24;
const wide = 2 * half - 1;
const usual = 0.25;
const speeds = [_]f32{ 1.875, 3.75, 7.5, 15, 30 };

pub const info = d.Info{ .name = "Lodestone", .what = "Tape machine", .words = "tape reel cassette saturation wow flutter lofi hysteresis studer ampex", .mix = 100, .params = &.{
    d.choice("SPEED", &.{ "1 7/8", "3 3/4", "7 1/2", "15", "30" }, 3), d.choice("TAPE", &.{ "Brown", "Black", "Chrome" }, 0),
    d.tenths("DRIVE DB", -120, 300, 60),                               d.range("BIAS", -100, 100, 20),
    d.knob("BUMP", 50),                                                d.knob("WOW", 12),
    d.knob("FLUTTER", 12),                                             d.knob("AGE", 0),
    d.tenths("HISS DB", -1000, -300, -1000),                           d.tenths("OUT DB", -360, 120, 0),
} };
pub fn init(alloc: std.mem.Allocator, rate: f32) !Tape {
    var past = try d.Line.init(alloc, later(rate) + 4);
    errdefer past.deinit(alloc);
    return .{ .past = past, .line = try .init(alloc, 2 * middle(rate) + 8), .rate = rate, .base = middle(rate) };
}
pub fn deinit(s: *Tape, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
    s.line.deinit(alloc);
}
/// How far behind the tape is read when it runs evenly.
fn middle(rate: f32) f32 {
    return @round(rate * 0.006);
}
fn later(rate: f32) f32 {
    return middle(rate) + d.Twice.delay + half - 1;
}
pub fn begin(s: *Tape, p: Reader(info.params), c: *const Clock) void {
    const kind = p.pick("TAPE");
    const drive = p.get("DRIVE DB");
    const bias = p.part("BIAS");
    const speed = p.pick("SPEED");
    s.age = p.part("AGE");
    const now = [6]f32{ @floatFromInt(kind), drive, bias, @floatFromInt(speed), s.age, p.get("BUMP") };
    const first = std.math.isNan(s.known[0]);
    if (first or !std.mem.eql(f32, now[0..3], s.known[0..3])) {
        // Black holds more, and chrome is harder to turn around.
        const soft = [_]f32{ 0.4, 0.62, 0.5 };
        s.setup = .init(d.linear(drive), soft[kind], bias - ([_]f32{ 0, -0.1, -0.35 })[kind], usual);
    }
    if (first or !std.mem.eql(f32, now[2..6], s.known[2..6])) {
        const inches = speeds[speed];
        const metres = inches * 0.0254;
        for (&s.goal, 0..) |*t, i| {
            var sum: f32 = 0;
            const bins = 32;
            for (0..bins) |k| {
                const share = (@as(f32, @floatFromInt(k)) + 0.5) / bins;
                sum += lost(share * c.rate / 2, metres, inches, s.age) * @cos(std.math.pi * share * @as(f32, @floatFromInt(i)));
            }
            const w = 0.5 + 0.5 * @cos(std.math.pi * @as(f32, @floatFromInt(i)) / half);
            t.* = sum / bins * w;
        }
        // Low tones are as long as the head is wide.
        s.bump_setup = .init(.bell, std.math.clamp(inches * 4.2, 28, 130), 1.1, p.part("BUMP") * 6, c.rate);
        // Much bias rubs out the highs again while they are written.
        s.erased_setup = .init(.high_shelf, 7000, 0.6, -@max(0, bias) * 6 * @min(2, 15 / inches), c.rate);
        if (first) s.taps = s.goal;
        const turns = [3]f64{ 0.55, 6.3, 9.7 * @sqrt(inches / 15) };
        for (&s.steps, turns) |*x, hz| x.* = hz / c.rate;
    }
    s.known = now;
    for (&s.taps, s.goal) |*t, g| t.* += (g - t.*) * 0.05;
    s.creep = d.corner(6, c.rate);
    const wow = p.part("WOW");
    const flutter = p.part("FLUTTER");
    s.wow = wow * wow * 0.0042 * c.rate;
    s.flutter = flutter * flutter * 0.00016 * c.rate;
    s.hiss = if (p.get("HISS DB") <= -100) 0 else p.gain("HISS DB");
    s.air_setup = .init(.high_shelf, 3000, 0.5, 9, c.rate);
    s.out = p.gain("OUT DB");
}
/// The share of a tone that the head still finds.
fn lost(hz: f32, metres: f32, inches: f32, age: f32) f32 {
    const k = std.math.tau * hz / metres;
    // Slow machines were built finer, and their highs are lifted on the way in.
    const fine = @sqrt(inches / 15);
    const gap = k * 2.2e-6 * fine / 2;
    const thick = k * 1.6e-6 * fine;
    const air = k * (0.12e-6 + 1.4e-6 * age) * fine;
    const through = if (gap < 0.01) 1 else @abs(@sin(gap) / gap);
    const deep = if (thick < 0.01) 1 else (1 - @exp(-thick)) / thick;
    return through * deep * @exp(-air);
}
fn written(s: *Tape, x: Pair) Pair {
    return s.oxide.tick(&s.setup, x);
}
pub fn tick(s: *Tape, x: Pair, _: Pair, _: f32) Pair {
    s.past.push(x);
    var y = s.twice.run(x, s, written);
    s.steady += (y - s.steady) * both(s.creep);
    y = s.erased.tick(&s.erased_setup, y - s.steady);
    // How far from even it runs just now.
    s.line.push(y);
    var off = both(0);
    if (s.wow > 0 or s.flutter > 0) {
        for (&s.phases, s.steps) |*p, step| {
            p.* += step;
            if (p.* >= 1) p.* -= 1;
        }
        const pace = 48000 / s.rate;
        for ([_]*[2]f32{ &s.stray, &s.scrape }, [_]f32{ 0.00006 * pace, 0.02 * pace }) |v, share| {
            v[0] += (s.noise.next() - v[0]) * share;
            v[1] += (v[0] - v[1]) * share;
        }
        const slow = @sin(std.math.tau * @as(f32, @floatCast(s.phases[0]))) * 0.75 + std.math.clamp(s.stray[1] * 130, -0.5, 0.5);
        const quick = @sin(std.math.tau * @as(f32, @floatCast(s.phases[1]))) + 0.5 * @sin(std.math.tau * @as(f32, @floatCast(s.phases[2]))) + s.scrape[1] * 0.4;
        off = both(slow * s.wow + quick * s.flutter);
        // An old one does not run straight past the head.
        off[1] += s.age * quick * s.flutter * 0.4;
    }
    y = s.line.apart(both(s.base) + off);
    // The head, as many frames later as its filter reaches ahead.
    s.at = if (s.at == 0) wide - 1 else s.at - 1;
    s.heard[s.at] = y;
    s.heard[s.at + wide] = y;
    const row = s.heard[s.at..][0..wide];
    y = row[half - 1] * both(s.taps[0]);
    for (s.taps[1..], 1..) |t, i| y += (row[half - 1 - i] + row[half - 1 + i]) * both(2 * t);
    y = s.bump.tick(&s.bump_setup, y);
    if (s.age > 0) y = s.worn(y);
    if (s.hiss > 0) y += s.air.tick(&s.air_setup, s.noise.pair()) * both(s.hiss);
    return y * both(s.out);
}
/// Where the coating has gone, it is quieter for a moment, and duller still.
fn worn(s: *Tape, x: Pair) Pair {
    if (s.hole_left > 0) {
        s.hole_left -= 1;
        if (s.hole_left == 0) s.hole_to = 0;
    } else if (@abs(s.noise.next()) < s.age * s.age * 3 / s.rate) {
        s.hole_to = @min(0.95, 0.3 + 0.6 * @abs(s.noise.next()) + 0.1 * s.age);
        s.hole_left = @intFromFloat(s.rate * (0.006 + 0.05 * @abs(s.noise.next())));
    }
    s.hole += (s.hole_to - s.hole) * d.reach(2, s.rate);
    s.dull += (x - s.dull) * both(d.corner(1200, s.rate));
    if (s.hole < 1e-4) return x;
    return (x + (s.dull - x) * both(s.hole)) * both(1 - 0.7 * s.hole);
}
pub fn dry(s: *const Tape, _: Pair) Pair {
    return s.past.tap(@intFromFloat(later(s.rate)));
}
pub fn behind(_: Reader(info.params), rate: f32) u32 {
    return @intFromFloat(later(rate));
}
