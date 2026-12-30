//! The parts that turn a sound down in Vintage Comp, Five-Band Comp and Dual Compressor: a
//! field-effect transistor, a lamp on a light cell, a pair of tubes, a
//! voltage-controlled amplifier or a bridge of diodes. `Core` is one of them with
//! what decides how far it turns, and `part` is what the sound goes through.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Core = @This();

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
    pub fn loops(c: Cell) bool {
        return c == .transistor or c == .diode;
    }
};
/// What a knob from 0 to 1 means between two times.
pub fn between(low: f32, high: f32, knob: f32) f32 {
    return low * std.math.pow(f32, high / low, knob);
}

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
/// How many dB each side is turned down, quickly and slowly, and in all.
fast: [2]f32 = @splat(0),
slow: [2]f32 = @splat(0),
cut: [2]f32 = @splat(0),

/// How fast it is, from two knobs that go from 0 to 1.
pub fn pace(s: *Core, quick: f32, back: f32, rate: f32) void {
    const t = s.cell.times();
    const attack = between(t[0], t[1], quick);
    // With all buttons in, it lets go sooner.
    const release = between(t[2], t[3], back) * @as(f32, if (s.all_in) 0.5 else 1);
    s.attack = d.reach(attack, rate);
    s.release = d.reach(release, rate);
    s.slow_attack = d.reach(@max(80, attack * 8), rate);
    s.slow_release = d.reach(if (s.cell == .optical) 700 + release * 12 else release * 8, rate);
}
/// How many dB a sound at full level loses in the end, about.
pub fn most(s: *const Core) f32 {
    return s.asked(0, 0) / (if (s.all_in) 20 else if (s.cell.loops() or s.cell == .optical) s.ratio else 1);
}

/// How many dB should go at this level, if `cut` are gone already. Those that
/// listen to themselves ask for `ratio - 1` for each dB that is still over.
fn asked(s: *const Core, level: f32, cut: f32) f32 {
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
    var s = Core{ .cell = cell, .threshold = threshold, .ratio = ratio };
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
/// The next frame of one side, that comes in at this level.
pub fn follow(s: *Core, side: usize, level: f32) void {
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

pub const Bend = struct { cell: Cell, gain: Pair, color: f32, all_in: bool };
/// The part itself, at twice the rate: it turns the sound down by `gain`, and
/// what goes through it bends it.
pub fn element(b: Bend, x: Pair) Pair {
    const c = both(b.color);
    const g = b.gain;
    return switch (b.cell) {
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
}
/// The part with the amplifier behind it.
pub fn part(b: Bend, x: Pair) Pair {
    const y = element(b, x);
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
