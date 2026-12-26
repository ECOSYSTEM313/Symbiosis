//! Old Badger: a compressor whose gain is turned down by one of five parts: a
//! field-effect transistor, a lamp on a light cell, a pair of tubes, a
//! voltage-controlled amplifier or a bridge of diodes. Each has its own times,
//! its own way of letting go, and bends the wave in its own way, more so the
//! further it turns down. The first two, and the diodes, listen to what they have
//! already turned down, as the old ones do. They are built after how such parts
//! behave and not after one machine, and nothing was measured from hardware.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Badger = @This();

pub const Cell = enum {
    transistor,
    optical,
    tube,
    vca,
    diode,
    pub const names = [_][]const u8{ "Transistor", "Optical", "Tube", "VCA", "Diodes" };
    /// The shortest and longest attack, then the same for the release, in
    /// milliseconds.
    pub fn times(c: Cell) [4]f32 {
        return switch (c) {
            .transistor => .{ 0.02, 0.8, 50, 1100 },
            .optical => .{ 5, 30, 40, 250 },
            .tube => .{ 0.2, 30, 100, 5000 },
            .vca => .{ 0.1, 30, 50, 1200 },
            .diode => .{ 0.5, 20, 100, 1500 },
        };
    }
    fn loops(c: Cell) bool {
        return c == .transistor or c == .diode;
    }
};
/// What a knob from 0 to 1 means between two times.
pub fn between(low: f32, high: f32, knob: f32) f32 {
    return low * std.math.pow(f32, high / low, knob);
}

pub const info = d.Info{ .name = "Old Badger", .what = "Vintage comp", .words = "compressor fet 1176 optical la-2a opto variable mu fairchild vca ssl bus glue diode bridge neve vintage dynamics leveler", .side = "Side", .cv = "Thresh", .env = "Reduce", .mix = 100, .params = &.{
    d.choice("CELL", &Cell.names, 0), d.tenths("THRESH", -600, 0, -200), d.fine("RATIO", 15, 200, 40),
    d.knob("ATTACK", 40),             d.knob("RELEASE", 40),             d.toggle("AUTO", false),
    d.toggle("ALL IN", false),        d.knob("COLOR", 30),               d.curved("KEY CUT", 20, 500, 20),
    d.knob("KEY TILT", 0),            d.knob("LINK", 100),               d.choice("SIDES", &.{ "L and R", "M and S" }, 0),
    d.toggle("MAKEUP", true),         d.tenths("GAIN DB", -240, 360, 0),
} };

twice: d.Twice = .{},
past: d.Line,
cell: Cell = .transistor,
threshold: f32 = -20,
ratio: f32 = 4,
attack: f32 = 1,
release: f32 = 1,
/// How the slow part of an automatic release, or of the light cell, lets go.
slow_attack: f32 = 1,
slow_release: f32 = 1,
automatic: bool = false,
all_in: bool = false,
color: f32 = 0,
gain: f32 = 1,
link: f32 = 1,
middle: bool = false,
sided: bool = false,
tilted: bool = false,
key: d.Svf = .{},
tilts: [2]d.Svf = @splat(.{}),
setups: [3]d.Svf.Setup = @splat(.{}),
/// How many dB each side is turned down, quickly and slowly, and in all.
fast: [2]f32 = @splat(0),
slow: [2]f32 = @splat(0),
cut: [2]f32 = @splat(0),
/// The gain a frame ago, and what stood still at the output.
last: Pair = both(1),
steady: Pair = both(0),
creep: f32 = 0,
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, _: f32) !Badger {
    _ = studio.curves();
    return .{ .past = try .init(alloc, d.Twice.delay + 1) };
}
pub fn deinit(s: *Badger, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Badger, p: Reader(info.params), c: *const Clock) void {
    s.cell = @fromBackingInt(@intCast(p.pick("CELL")));
    s.threshold = p.get("THRESH");
    s.ratio = p.get("RATIO");
    s.all_in = p.on("ALL IN") and s.cell == .transistor;
    s.automatic = p.on("AUTO") or s.cell == .optical;
    const t = s.cell.times();
    const attack = between(t[0], t[1], p.part("ATTACK"));
    // With all buttons in, it lets go sooner.
    const release = between(t[2], t[3], p.part("RELEASE")) * @as(f32, if (s.all_in) 0.5 else 1);
    s.attack = d.reach(attack, c.rate);
    s.release = d.reach(release, c.rate);
    s.slow_attack = d.reach(@max(80, attack * 8), c.rate);
    s.slow_release = d.reach(if (s.cell == .optical) 700 + release * 12 else release * 8, c.rate);
    s.color = p.part("COLOR");
    s.link = p.part("LINK");
    s.middle = p.pick("SIDES") == 1;
    s.sided = c.sided;
    s.setups[0] = .init(.high, p.get("KEY CUT"), std.math.sqrt1_2, 0, c.rate);
    const tilt = p.part("KEY TILT");
    s.tilted = tilt > 0;
    s.setups[1] = .init(.low_shelf, 200, 0.5, -12 * tilt, c.rate);
    s.setups[2] = .init(.high_shelf, 3000, 0.5, 9 * tilt, c.rate);
    // Half of what a signal at full level loses.
    s.gain = d.linear(p.get("GAIN DB") + if (p.on("MAKEUP")) 0.5 * s.asked(0, 0) / (if (s.all_in) 20 else if (s.cell.loops() or s.cell == .optical) s.ratio else 1) else 0);
    s.creep = d.corner(4, c.rate);
}

/// How many dB should go at this level, if `cut` are gone already. Those that
/// listen to themselves ask for `ratio - 1` for each dB that is still over.
fn asked(s: *const Badger, level: f32, cut: f32) f32 {
    const over = level - s.threshold;
    return switch (s.cell) {
        .transistor => soft(over, 2) * ((if (s.all_in) 20 else s.ratio) - 1),
        .diode => soft(over, 6) * (s.ratio - 1),
        .optical => soft(over - cut, 10) * (s.ratio - 1),
        .vca => soft(over, 4) * (1 - 1 / s.ratio),
        // The further over, the higher the ratio.
        .tube => blk: {
            const x = @max(0, over);
            const r = s.ratio;
            const gives = 12.0;
            break :blk x - (x / r + gives / r * @log(r - (r - 1) * @exp(-x / gives)));
        },
    };
}
/// How many dB are gone in the end at a steady level, for the panel.
pub fn rests(cell: Cell, threshold: f32, ratio: f32, level: f32) f32 {
    var s = Badger{ .past = undefined, .cell = cell, .threshold = threshold, .ratio = ratio };
    if (cell.loops()) return s.asked(level, 0) / ratio;
    var cut: f32 = 0;
    // What listens to itself settles where it asks for what it has.
    if (cell == .optical) {
        for (0..60) |_| cut += (s.asked(level, cut) - cut) / (2 * ratio);
    } else cut = s.asked(level, 0);
    return cut;
}
fn soft(over: f32, knee: f32) f32 {
    if (2 * over <= -knee) return 0;
    if (2 * over >= knee) return over;
    return (over + knee / 2) * (over + knee / 2) / (2 * knee);
}
fn follow(s: *Badger, side: usize, level: f32) void {
    const fast = &s.fast[side];
    const slow = &s.slow[side];
    const want = s.asked(level, s.cut[side]);
    if (s.cell.loops()) {
        // What it asks for shrinks with what it does. Solved for the end of the
        // step, this stands still at any ratio and speed.
        const pull = (if (s.all_in) 20 else s.ratio) - 1;
        const up = s.attack * (1 + pull) / (1 + s.attack * pull);
        const rest = want / (1 + pull);
        fast.* += (rest - fast.*) * if (rest > fast.*) up else s.release;
    } else fast.* += (want - fast.*) * if (want > fast.*) s.attack else s.release;
    const to = if (s.cell.loops()) want / (if (s.all_in) 20 else s.ratio) else want;
    // The longer and deeper a light cell has been lit, the longer it glows.
    const lets = if (s.cell == .optical) s.slow_release / (1 + slow.* * 0.15) else s.slow_release;
    slow.* += (to - slow.*) * if (to > slow.*) s.slow_attack else lets;
    s.cut[side] = @min(60, if (s.automatic) (if (s.cell == .optical) 0.55 * fast.* + 0.45 * slow.* else @max(fast.*, 0.8 * slow.*)) else fast.*);
}

const Bend = struct { cell: Cell, gain: Pair, color: f32, all_in: bool };
/// The part itself, at twice the rate: it turns the sound down by `gain`, and
/// what goes through it bends it.
fn part(b: Bend, x: Pair) Pair {
    const c = both(b.color);
    const g = b.gain;
    const y = switch (b.cell) {
        // The channel conducts a little better one way than the other, and only
        // while it conducts at all.
        .transistor => blk: {
            const v = x * g;
            const held = d.limit(v, 0.5);
            const uneven = c * both(if (b.all_in) 0.95 else 0.6) * (both(1) - g);
            break :blk v + uneven * held * held;
        },
        // A resistor made of light bends next to nothing.
        .optical => x * g,
        // Two tubes that push and pull. Their gain goes with the root of the
        // current that is left, so that little is left to go through when they are
        // turned far down: then a peak shuts one of them.
        .tube => blk: {
            const e = @max(both(0.02), g * g) * both(4) / (c + both(0.15));
            const up = @max(both(0), e + x);
            const down = @max(both(0), e - x);
            break :blk (up * @sqrt(up) - down * @sqrt(down)) * g / (both(3) * @sqrt(e));
        },
        .vca => blk: {
            const v = x * g;
            const k = c * both(0.6);
            break :blk v - k * v * v * v / (both(3) * (both(1) + v * v));
        },
        // Current through the bridge can only grow to what it is fed, so a peak
        // gets through where a soft sound does not.
        .diode => blk: {
            const k = both(1) / g - both(1);
            const room = both(0.13) / (c + both(0.1));
            var v = x * g;
            for (0..3) |_| {
                const t = d.tanh(v / room);
                v -= (v + k * room * t - x) / (both(1) + k * (both(1) - t * t));
            }
            break :blk v;
        },
    };
    // The amplifier behind it.
    const kind: studio.Circuit = switch (b.cell) {
        .transistor, .diode => .class_a,
        .optical, .tube => .triode,
        .vca => return y,
    };
    if (b.color <= 0) return y;
    const drive = both(0.2 + b.color);
    const curve = &studio.curves()[@backingInt(kind)];
    return y + (curve.at(y * drive) / drive - y) * both(@min(1, b.color * 2));
}

pub fn tick(s: *Badger, in: Pair, side: Pair, cv: f32) Pair {
    s.past.push(in);
    var x = in;
    var key = if (s.sided) side else in;
    if (s.middle) {
        x = .{ (x[0] + x[1]) * 0.5, (x[0] - x[1]) * 0.5 };
        key = .{ (key[0] + key[1]) * 0.5, (key[0] - key[1]) * 0.5 };
    }
    key = s.key.tick(&s.setups[0], key);
    if (s.tilted) key = s.tilts[1].tick(&s.setups[2], s.tilts[0].tick(&s.setups[1], key));
    const levels = [2]f32{ d.decibels(@abs(key[0])) - cv * 24, d.decibels(@abs(key[1])) - cv * 24 };
    const most = @max(levels[0], levels[1]);
    for (0..2) |i| s.follow(i, levels[i] + (most - levels[i]) * s.link);
    s.env = @min(1, @max(s.cut[0], s.cut[1]) / 24);
    const now = Pair{ d.linear(-s.cut[0]), d.linear(-s.cut[1]) };
    const halves = s.twice.rise(x);
    var bend = Bend{ .cell = s.cell, .gain = (s.last + now) * both(0.5), .color = s.color, .all_in = s.all_in };
    const early = part(bend, halves[0]);
    bend.gain = now;
    var y = s.twice.fall(.{ early, part(bend, halves[1]) });
    s.last = now;
    s.steady += (y - s.steady) * both(s.creep);
    y -= s.steady;
    if (s.middle) y = .{ y[0] + y[1], y[0] - y[1] };
    return y * both(s.gain);
}
pub fn dry(s: *const Badger, _: Pair) Pair {
    return s.past.tap(d.Twice.delay);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
