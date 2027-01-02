//! Causeway: the fixed filter bank 914 of Moog's modular system. Each of its
//! twelve bands is two coils and two capacitors, half an octave above the one
//! before, and nothing in it moves. What moves here is how loud they are: they can
//! come and go in patterns, in time with the song, as in the bank that Moog put
//! into a pedal thirty years later.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Reader = d.Reader;
const Clock = d.Clock;
const both = d.both;
const Bank = @This();

pub const bands = 12;
/// Where the bands are, and the two coils of each in henries.
const Band = struct { name: []const u8, hz: f32, coils: [2]f32 };
const table = [bands]Band{
    .{ .name = "125", .hz = 125, .coils = .{ 3, 2.5 } },
    .{ .name = "175", .hz = 175, .coils = .{ 2.5, 1.5 } },
    .{ .name = "250", .hz = 250, .coils = .{ 1.5, 1.2 } },
    .{ .name = "350", .hz = 350, .coils = .{ 1.2, 0.8 } },
    .{ .name = "500", .hz = 500, .coils = .{ 0.8, 0.6 } },
    .{ .name = "700", .hz = 700, .coils = .{ 0.6, 0.4 } },
    .{ .name = "1K", .hz = 1000, .coils = .{ 0.4, 0.3 } },
    .{ .name = "1.4K", .hz = 1400, .coils = .{ 0.3, 0.2 } },
    .{ .name = "2K", .hz = 2000, .coils = .{ 0.2, 0.15 } },
    .{ .name = "2.8K", .hz = 2800, .coils = .{ 0.15, 0.1 } },
    .{ .name = "4K", .hz = 4000, .coils = .{ 0.1, 0.075 } },
    .{ .name = "5.6K", .hz = 5600, .coils = .{ 0.075, 0.05 } },
};
/// The ends of the row, as two filters each: where they are, and how much they
/// ring. Worked out from the 907A, whose drawing has all of the values, and moved
/// to where this row ends.
const End = [2][2]f32;
const lowest = End{ .{ 69.8, 0.531 }, .{ 104, 2.576 } };
const highest = End{ .{ 6992, 2.892 }, .{ 12555, 0.539 } };
/// Into the first coil, on to the second one, and out to the others.
const resistors = [3]f32{ 47e3, 22e3, 33e3 };

/// The two widths of a band, as shares of its frequency. Two coils that share a
/// resistor do as two filters that do not, but for these. `ring` is what the
/// coils themselves would do.
pub fn widths(hz: f32, coils: [2]f32, ring: f32) [2]f32 {
    const pass = 1 / resistors[1];
    var x: [2]f32 = undefined;
    var g: [2]f32 = undefined;
    for (&x, &g, coils, [2]f32{ resistors[0], resistors[2] }) |*ohms, *load, henries, other| {
        ohms.* = std.math.tau * hz * henries;
        load.* = 1 / other + pass + 1 / (ring * ohms.*);
    }
    const b = (g[0] * x[0] + g[1] * x[1]) / 2;
    const root = @sqrt(b * b - (g[0] * g[1] - pass * pass) * x[0] * x[1]);
    return .{ b + root, b - root };
}

const patterns = [_][]const u8{ "Off", "Up", "Down", "Up, down", "Outward", "Inward", "In turns", "Stairs", "Gears", "Rain", "Swarm" };
/// Whether a band comes in with this step. The same step always does the same, so
/// that a song sounds the same each time.
pub fn plays(pattern: usize, step: u32, band: u32) bool {
    const mix = struct {
        fn f(x: u32) u32 {
            var h = x *% 0x9e3779b9 +% 0x7f4a7c15;
            h = (h ^ h >> 15) *% 0x85ebca6b;
            h = (h ^ h >> 13) *% 0xc2b2ae35;
            return h ^ h >> 16;
        }
    }.f;
    const half = bands / 2;
    // From the middle to both ends.
    const from = if (band < half) half - 1 - band else band - half;
    return switch (pattern) {
        1 => band == step % bands,
        2 => band == bands - 1 - step % bands,
        3 => band == @min(step % (2 * bands - 2), 2 * bands - 2 - step % (2 * bands - 2)),
        4 => from == step % half,
        5 => from == half - 1 - step % half,
        6 => band % 2 == step % 2,
        7 => (band + 4 - step % 4) % 4 == 0,
        // Each of five wheels turns at its own pace.
        8 => (step + band) % (3 + band % 5) == 0,
        9 => band == mix(step) % bands,
        10 => mix(step *% bands +% band) % 3 == 0,
        else => true,
    };
}

filters: [bands][2]d.Svf = @splat(@splat(.{})),
setups: [bands][2]d.Svf.Setup = undefined,
ends: [2][2]d.Svf = @splat(@splat(.{})),
end_setups: [2][2]d.Svf.Setup = undefined,
/// How loud each of the bands is, and the two ends.
levels: [bands + 2]f32 = @splat(-1),
goals: [bands + 2]f32 = @splat(0),
near: f32 = 1,
/// How far each band is open, and whether it is still on its way up.
open: [bands]f32 = @splat(1),
rises: [bands]bool = @splat(false),
steps: d.Lfo = .{},
/// The step that was last, if there was one.
step: ?u32 = null,
pattern: usize = 0,
/// How far the patterns close the bands, and how far they should.
depth: f32 = -1,
deep: f32 = 0,
attack: f32 = 1,
decay: f32 = 1,
out: f32 = 1,
rate: f32 = 48000,
ring: f32 = 20,
/// In octaves: what the knob says, what the jack adds, and for which sum of both
/// the filters are set up.
shift: f32 = 0,
moved: f32 = std.math.nan(f32),
count: u32 = 0,

const Reads = Reader(info.params);
const own = blk: {
    var a: [bands + 2]d.Param = undefined;
    a[0] = d.knob("LOW", 70);
    for (table, 1..) |x, i| a[i] = d.knob(x.name, 70);
    a[bands + 1] = d.knob("HIGH", 70);
    break :blk a;
};
pub const info = d.Info{ .name = "Causeway", .what = "Fixed filters", .words = "fixed filter bank stepped comb bands pattern sequencer resonant", .cv = "Shift", .mix = 100, .params = &(own ++ [_]d.Param{
    .{ .name = "COILS", .min = 5, .max = 80, .initial = 20, .log = true },
    d.range("SHIFT", -24, 24, 0),
    d.choice("PATTERN", &patterns, 0),
    d.choice("STEP", &d.sync_names, 3),
    d.Param{ .name = "STEP HZ", .min = 10, .max = 5000, .initial = 800, .log = true, .digits = 2 },
    d.knob("DEPTH", 100),
    d.fine("ATTACK", 5, 10000, 20),
    d.curved("DECAY", 5, 5000, 180),
    d.tenths("OUT DB", -240, 240, 30),
}) };

pub fn begin(s: *Bank, p: Reads, c: *const Clock) void {
    s.rate = c.rate;
    inline for (own, 0..) |x, i| s.goals[i] = p.part(x.name);
    s.near = 1 - @exp(-1 / (0.01 * c.rate));
    s.pattern = p.pick("PATTERN");
    s.deep = if (s.pattern == 0) 0 else p.part("DEPTH");
    if (s.depth < 0) s.depth = s.deep;
    s.attack = d.reach(p.get("ATTACK") / 2.4, c.rate);
    // After the time on the knob, a tenth is left.
    s.decay = @exp(-2300 / (p.get("DECAY") * c.rate));
    s.out = p.gain("OUT DB");
    s.shift = p.get("SHIFT") / 12;
    if (p.get("COILS") != s.ring) {
        s.ring = p.get("COILS");
        s.moved = std.math.nan(f32);
    }
    s.steps.begin(c, p.get("STEP HZ"), p.pick("STEP"));
    s.count = 0;
}
fn tune(s: *Bank, octaves: f32) void {
    s.moved = octaves;
    const by = @exp2(octaves);
    for (&s.setups, table) |*to, band| for (to, widths(band.hz, band.coils, s.ring)) |*setup, width| {
        setup.* = .init(.band, band.hz * by, 1 / width, 0, s.rate);
    };
    for (&s.end_setups, [2]End{ lowest, highest }, [2]d.Svf.Kind{ .low, .high }) |*to, end, kind| {
        // Near half the rate, filters stand closer together than they should.
        // Both of them have to do so as one.
        const first = @tan(std.math.pi * @min(0.45, end[0][0] * by / s.rate));
        for (to, end) |*setup, x| setup.* = .init(kind, s.rate / std.math.pi * std.math.atan(first * x[0] / end[0][0]), x[1], 0, s.rate);
    }
}
pub fn tick(s: *Bank, x: Pair, _: Pair, cv: f32) Pair {
    // Sixteen frames are too short to hear a step.
    if (s.count % 16 == 0) {
        const octaves = std.math.clamp(s.shift + 2 * cv, -3, 3);
        if (!(@abs(octaves - s.moved) < 1e-4)) s.tune(octaves);
    }
    s.count +%= 1;
    if (s.step != s.steps.cycle) {
        s.step = s.steps.cycle;
        for (&s.rises, 0..) |*up, k| if (plays(s.pattern, s.steps.cycle, @intCast(k))) {
            up.* = true;
        };
    }
    s.steps.next();
    s.depth += (s.deep - s.depth) * s.near;
    for (&s.levels, s.goals) |*level, goal| level.* = if (level.* < 0) goal else level.* + (goal - level.*) * s.near;
    var sum = s.ends[0][1].tick(&s.end_setups[0][1], s.ends[0][0].tick(&s.end_setups[0][0], x)) * both(s.levels[0]);
    sum += s.ends[1][1].tick(&s.end_setups[1][1], s.ends[1][0].tick(&s.end_setups[1][0], x)) * both(s.levels[bands + 1]);
    for (&s.filters, &s.setups, &s.open, &s.rises, s.levels[1 .. bands + 1]) |*filter, *setup, *open, *up, level| {
        if (up.*) {
            // It heads a little further, so that it gets there.
            open.* += (1.1 - open.*) * s.attack;
            if (open.* >= 1) {
                open.* = 1;
                up.* = false;
            }
        } else open.* *= s.decay;
        const y = filter[1].tick(&setup[1], filter[0].tick(&setup[0], x));
        sum += y * both(level * (1 - s.depth + s.depth * open.*));
    }
    return sum * both(s.out);
}
