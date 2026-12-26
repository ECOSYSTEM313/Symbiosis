//! Maple Seed: a speaker that turns, like the seed that sinks down from a tree. A
//! horn turns with the treble and a drum with the bass, each at its own pace, and
//! both take their time to get faster and slower. What comes towards you is
//! brighter, louder and higher, and what goes away is not. **Fast** is a jack that
//! a wheel or a gate can hold.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Seed = @This();

pub const info = d.Info{ .name = "Maple Seed", .what = "Turning speaker", .words = "leslie rotary speaker organ hammond doppler tremolo horn vibrato", .cv = "Fast", .whole = true, .mix = 100, .params = &.{
    d.choice("SPEED", &.{ "Slow", "Stopped", "Fast" }, 0),                                     .{ .name = "SLOW HZ", .min = 10, .max = 300, .initial = 80, .digits = 2, .log = true },
    .{ .name = "FAST HZ", .min = 300, .max = 1200, .initial = 670, .digits = 2, .log = true }, d.knob("INERTIA", 50),
    d.range("BALANCE", -100, 100, 0),                                                          d.knob("DOPPLER", 60),
    d.knob("NEAR", 50),                                                                        d.range("ANGLE", 0, 180, 110),
    d.knob("DRIVE", 20),                                                                       d.knob("BOX", 30),
} };

const Rotor = struct { turn: f32 = 0, speed: f32 = 0 };
horn: Rotor = .{},
drum: Rotor = .{ .turn = 0.3 },
lines: [2]d.Line,
low: [2]d.Svf = @splat(.{}),
high: [2]d.Svf = @splat(.{}),
setups: [2]d.Svf.Setup = @splat(.{}),
/// The treble that each microphone hears of a horn that looks away.
dull: Pair = both(0),
dulls: f32 = 1,
goals: [2]f32 = @splat(0),
fast: [2]f32 = @splat(0),
up: [2]f32 = @splat(1),
down: [2]f32 = @splat(1),
doppler: f32 = 0,
near: f32 = 0,
angle: f32 = 0,
drive: f32 = 0,
box: f32 = 0,
levels: [2]f32 = @splat(1),
rate: f32 = 48000,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Seed {
    var a = try d.Line.init(alloc, rate * 0.02);
    errdefer a.deinit(alloc);
    return .{ .lines = .{ a, try .init(alloc, rate * 0.02) }, .rate = rate };
}
pub fn deinit(s: *Seed, alloc: std.mem.Allocator) void {
    for (&s.lines) |*l| l.deinit(alloc);
}
pub fn begin(s: *Seed, p: Reader(info.params), c: *const Clock) void {
    const slow = p.get("SLOW HZ");
    const quick = p.get("FAST HZ");
    // The drum turns a little slower than the horn, the other way round.
    s.fast = .{ quick, quick * 0.86 };
    s.goals = switch (p.pick("SPEED")) {
        0 => .{ slow, slow * 0.9 },
        1 => .{ 0, 0 },
        else => s.fast,
    };
    const heavy = 0.1 + 1.8 * p.part("INERTIA");
    s.up = .{ d.reach(700 * heavy, c.rate), d.reach(3500 * heavy, c.rate) };
    s.down = .{ d.reach(1000 * heavy, c.rate), d.reach(2800 * heavy, c.rate) };
    s.doppler = p.part("DOPPLER");
    s.near = p.part("NEAR");
    s.angle = p.get("ANGLE") / 360;
    s.drive = p.part("DRIVE");
    s.box = p.part("BOX");
    const lean = p.part("BALANCE");
    s.levels = .{ @min(1, 1 + lean), @min(1, 1 - lean) };
    s.dulls = d.corner(1400, c.rate);
    s.setups = .{ .init(.low, 800, std.math.sqrt1_2, 0, c.rate), .init(.high, 800, std.math.sqrt1_2, 0, c.rate) };
}
/// How far the horn, or the drum, looks at each microphone: 1 towards it, -1 away.
fn looks(s: *const Seed, turn: f32) Pair {
    const a = Pair{ turn - s.angle / 2, turn + s.angle / 2 } * both(std.math.tau);
    return @cos(a);
}
pub fn tick(s: *Seed, in: Pair, _: Pair, cv: f32) Pair {
    const goals = if (cv >= 0.5) s.fast else s.goals;
    for ([_]*Rotor{ &s.horn, &s.drum }, goals, s.up, s.down) |r, goal, up, down| {
        r.speed += (goal - r.speed) * if (goal > r.speed) up else down;
        r.turn += r.speed / s.rate;
        r.turn -= @floor(r.turn);
    }
    var x = both((in[0] + in[1]) * 0.5);
    if (s.drive > 0) {
        // The tubes of its amplifier, which lean to one side.
        const k = both(1 + 5 * s.drive * s.drive);
        const lean = both(0.12 * s.drive);
        x = (d.tanh(x * k + lean) - d.tanh(lean)) / @sqrt(k);
    }
    const low = s.low[1].tick(&s.setups[0], s.low[0].tick(&s.setups[0], x));
    const high = s.high[1].tick(&s.setups[1], s.high[0].tick(&s.setups[1], x));
    s.lines[0].push(high);
    s.lines[1].push(low);
    // The mouth of the horn moves by some 18 cm, which is half a millisecond of
    // sound. The wood around it sends some of that back later.
    const ms = s.rate / 1000;
    const eye = s.looks(s.horn.turn);
    const away = both(1.2 * ms) - eye * both(0.55 * ms * s.doppler);
    var y = s.lines[0].apart(away);
    s.dull += (y - s.dull) * both(s.dulls);
    const towards = (both(1) + eye) * both(0.5);
    // Close by, the difference between front and back is greater.
    const back = both(1 - 0.85 * s.near);
    y = s.dull + (y - s.dull) * (both(0.25) + both(0.75) * towards);
    y *= back + (both(1) - back) * towards * towards;
    if (s.box > 0) {
        const other = s.looks(s.horn.turn + 0.5);
        y += s.lines[0].apart(both(4.1 * ms) - other * both(0.55 * ms * s.doppler)) * (both(1) + other) * both(0.22 * s.box);
        y += d.swap(s.lines[0].apart(both(7.3 * ms) - eye * both(0.4 * ms * s.doppler))) * both(0.16 * s.box);
    }
    const under = s.looks(1 - s.drum.turn);
    var z = s.lines[1].apart(both(1.2 * ms) - under * both(0.12 * ms * s.doppler));
    z *= both(1 - 0.35 * s.near) + under * both(0.3 * s.near);
    return y * both(1.35 * s.levels[0]) + z * both(1.15 * s.levels[1]);
}
