//! Filter Cube: a cube with a filter at each of its eight corners. A point inside it is a
//! filter of its own, made of all eight, the more of each the nearer it lies. The
//! corners have six parts each. Between two corners the parts wander from where they
//! are in the one to where they are in the other, in octaves, and every place on the
//! way is as stable as the ends.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Geode = @This();

pub const Cube = enum {
    vowels,
    passes,
    stones,
    overtones,
    combs,
    hollows,
    pub const names = [_][]const u8{ "Vowels", "Passes", "Stones", "Overtones", "Combs", "Hollows" };
};
const move_names = [_][]const u8{ "Off", "Circle", "Spiral", "Corners", "Drift" };
pub const info = d.Info{ .name = "Filter Cube", .what = "Filter cube", .words = "morphing filter morpheus z-plane formant vowel emu multidimensional xyz resonator", .cv = "Morph", .mix = 100, .params = &.{
    d.choice("CUBE", &Cube.names, 0),   d.knob("X", 20),                                                                        d.knob("Y", 30),                  d.knob("Z", 0),
    d.range("FREQ", -48, 48, 0),        d.knob("RESO", 50),                                                                     d.choice("MOVE", &move_names, 0), d.knob("AMOUNT", 50),
    d.choice("SYNC", &d.sync_names, 0), .{ .name = "RATE HZ", .min = 1, .max = 2000, .initial = 25, .log = true, .digits = 2 }, d.tenths("OUT DB", -240, 240, 0),
} };

const parts = 6;
const Part = struct { kind: d.Svf.Kind = .all, hz: f32 = 1000, q: f32 = 1, db: f32 = 0 };
fn bell(hz: f32, q: f32, db: f32) Part {
    return .{ .kind = .bell, .hz = hz, .q = q, .db = db };
}
fn pass(kind: d.Svf.Kind, hz: f32, q: f32) Part {
    return .{ .kind = kind, .hz = hz, .q = q };
}
/// A mouth: four resonances, and what the lips and the air let through.
fn mouth(f: [4]f32) [parts]Part {
    return .{ bell(f[0], 5, 20), bell(f[1], 7, 21), bell(f[2], 9, 17), bell(f[3], 9, 12), pass(.low, 5200, 0.8), pass(.high, 90, 0.7) };
}
fn peaks(root: f32, ratios: [parts]f32, q: f32, db: f32) [parts]Part {
    var a: [parts]Part = undefined;
    for (&a, ratios) |*p, r| p.* = bell(@min(14000, root * r), q, db);
    return a;
}
fn dips(root: f32, step: f32, q: f32) [parts]Part {
    var a: [parts]Part = undefined;
    for (&a, 0..) |*p, i| p.* = pass(.notch, root * std.math.pow(f32, step, @floatFromInt(i)), q);
    return a;
}
/// The corners in the order of the bits of their number: X, then Y, then Z.
fn cornersOf(cube: Cube) [8][parts]Part {
    const still = Part{ .kind = .bell, .hz = 1000, .q = 1, .db = 0 };
    return switch (cube) {
        // Two mouths, one longer than the other.
        .vowels => .{
            mouth(.{ 730, 1090, 2440, 3500 }), mouth(.{ 530, 1840, 2480, 3600 }), mouth(.{ 570, 840, 2410, 3400 }), mouth(.{ 270, 2290, 3010, 3900 }),
            mouth(.{ 640, 1190, 2100, 3000 }), mouth(.{ 490, 1350, 1690, 3000 }), mouth(.{ 300, 870, 2240, 3100 }), mouth(.{ 250, 1750, 2150, 3200 }),
        },
        .passes => .{
            .{ pass(.low, 300, 0.6), pass(.low, 300, 3.5), still, still, still, still },
            .{ pass(.high, 2500, 0.6), pass(.high, 2500, 3.5), still, still, still, still },
            .{ pass(.high, 700, 0.8), pass(.low, 700, 4), still, still, still, still },
            .{ pass(.notch, 900, 0.5), pass(.notch, 1100, 0.5), still, still, still, still },
            .{ pass(.low, 1200, 0.7), pass(.low, 1200, 0.7), bell(140, 2, 16), bell(1200, 6, 14), still, still },
            .{ pass(.high, 200, 0.7), pass(.high, 200, 2), bell(6000, 1, 12), still, still, still },
            .{ pass(.high, 400, 1), pass(.low, 3000, 1), bell(700, 8, 20), bell(1900, 8, 20), still, still },
            .{ still, still, still, still, still, still },
        },
        // The tones of things that nobody has found yet, from a pebble to a rock.
        .stones => .{
            peaks(420, .{ 1, 2.32, 4.25, 6.63, 9.38, 12.4 }, 22, 24), peaks(300, .{ 1, 1.59, 2.14, 2.65, 3.16, 3.65 }, 22, 24),
            peaks(180, .{ 1, 2.76, 5.4, 8.93, 13.3, 18.6 }, 25, 24),  peaks(620, .{ 1, 1.18, 1.56, 2, 2.51, 2.66 }, 25, 24),
            peaks(95, .{ 1, 2.32, 4.25, 6.63, 9.38, 12.4 }, 16, 24),  peaks(110, .{ 1, 1.59, 2.14, 2.65, 3.16, 3.65 }, 16, 24),
            peaks(60, .{ 1, 2.76, 5.4, 8.93, 13.3, 18.6 }, 18, 24),   peaks(1400, .{ 1, 1.18, 1.56, 2, 2.51, 2.66 }, 25, 24),
        },
        .overtones => .{
            peaks(110, .{ 1, 2, 3, 4, 5, 6 }, 14, 20),   peaks(110, .{ 1, 3, 5, 7, 9, 11 }, 16, 20),
            peaks(110, .{ 2, 4, 6, 8, 10, 12 }, 16, 20), peaks(110, .{ 7, 8, 9, 10, 11, 12 }, 24, 20),
            peaks(110, .{ 1, 1.5, 2, 3, 4, 6 }, 16, 20), peaks(110, .{ 1, 2, 4, 8, 16, 32 }, 10, 20),
            peaks(110, .{ 2, 2.5, 3, 4, 5, 6 }, 18, 20), peaks(110, .{ 12, 16, 20, 24, 30, 36 }, 20, 20),
        },
        .combs => .{
            dips(120, 1.5, 2),  dips(500, 1.5, 2),   dips(250, 1.25, 4), dips(900, 1.25, 4),
            dips(90, 2.2, 1.5), dips(350, 1.8, 1.2), dips(400, 1.12, 8), dips(1800, 1.3, 3),
        },
        .hollows => .{
            .{ bell(55, 3, 18), bell(160, 3, 10), pass(.low, 900, 1), still, still, still },
            .{ bell(80, 5, 20), bell(240, 5, 14), bell(720, 5, 8), pass(.low, 2600, 0.7), still, still },
            .{ bell(120, 6, 18), pass(.notch, 380, 0.8), bell(1100, 6, 18), pass(.notch, 2600, 0.8), still, still },
            .{ pass(.high, 300, 2), bell(520, 9, 20), bell(1560, 9, 16), pass(.low, 4000, 1), still, still },
            .{ bell(45, 2, 16), pass(.notch, 200, 0.6), pass(.low, 500, 2.5), still, still, still },
            .{ pass(.notch, 150, 0.5), bell(400, 4, 14), pass(.notch, 1000, 0.5), bell(3000, 4, 14), still, still },
            .{ bell(200, 12, 24), bell(300, 12, 24), pass(.low, 1800, 0.7), still, still, still },
            .{ pass(.high, 900, 1.2), bell(3500, 3, 14), bell(7000, 3, 12), still, still, still },
        },
    };
}
/// One part at one corner, in what can be mixed: octaves above a hertz, octaves of
/// width, and the shares of the input, the middle and the low end.
const V = @Vector(8, f32);
const Mixed = struct { hz: V, wide: V, in: V, band: V, low: V };
const Corners = struct {
    parts: [parts]Mixed,
    /// What each corner adds to pink noise, in decibels, taken back.
    level: V,
    fn init(cube: Cube, reso: f32) Corners {
        const all = cornersOf(cube);
        var c: Corners = undefined;
        for (&c.parts, 0..) |*to, k| {
            var a: [5][8]f32 = undefined;
            for (all, 0..) |corner, i| {
                const p = corner[k];
                // Half way up, everything rings as it says in the table.
                const db = p.db * 2 * reso;
                const amp = @exp(db * (std.math.ln10 / 40.0));
                const q = if (p.kind == .bell) p.q * amp else @max(0.5, p.q * @exp2(4 * reso - 2));
                const x: [3]f32 = switch (p.kind) {
                    .bell => .{ 1, amp * amp - 1, 0 },
                    .low => .{ 0, 0, 1 },
                    .high => .{ 1, -1, -1 },
                    .notch => .{ 1, -1, 0 },
                    else => .{ 1, 0, 0 },
                };
                a[0][i] = @log2(p.hz);
                a[1][i] = -@log2(q);
                for (a[2..], x) |*row, v| row[i] = v;
            }
            to.* = .{ .hz = a[0], .wide = a[1], .in = a[2], .band = a[3], .low = a[4] };
        }
        var level: [8]f32 = undefined;
        for (&level, 0..) |*l, i| {
            var one: [8]f32 = @splat(0);
            one[i] = 1;
            const at = c.blend(one, 0);
            var sum: f32 = 0;
            const many = 48;
            for (0..many) |n| {
                const y = response(&at, 60 * @exp2(@as(f32, @floatFromInt(n)) * 7.3 / many));
                sum += y * y;
            }
            l.* = -10 * std.math.log10(@max(1e-4, sum / many));
        }
        c.level = level;
        return c;
    }
    /// The filter at a point, given how much of each corner is in it.
    fn blend(c: *const Corners, weights: V, shift: f32) [parts][5]f32 {
        var out: [parts][5]f32 = undefined;
        for (&out, &c.parts) |*o, *p| {
            const width = @exp2(@reduce(.Add, p.wide * weights));
            o.* = .{ @exp2(@reduce(.Add, p.hz * weights) + shift), width, @reduce(.Add, p.in * weights), width * @reduce(.Add, p.band * weights), @reduce(.Add, p.low * weights) };
        }
        return out;
    }
};
/// How much of a tone comes through all parts of a filter.
fn response(filter: *const [parts][5]f32, hz: f32) f32 {
    var y: f32 = 1;
    for (filter) |p| {
        const w = hz / p[0];
        // Over s² + ks + 1 stand the input, the middle and the low end.
        const re = 1 - w * w;
        const im = p[1] * w;
        const top_re = p[2] * re + p[4];
        const top_im = (p[2] * p[1] + p[3]) * w;
        y *= @sqrt((top_re * top_re + top_im * top_im) / (re * re + im * im));
    }
    return y;
}
fn weigh(point: [3]f32) V {
    var w: [8]f32 = undefined;
    for (&w, 0..) |*o, i| {
        o.* = 1;
        for (point, 0..) |v, axis| o.* *= if (i >> @intCast(axis) & 1 != 0) v else 1 - v;
    }
    return w;
}
/// For the panel: the response at a point in decibels, at as many places as there are
/// from 40 Hz up over nine octaves.
pub fn picture(cube: Cube, point: [3]f32, half_steps: f32, reso: f32, out: []f32) void {
    const c = Corners.init(cube, reso);
    const weights = weigh(point);
    const filter = c.blend(weights, half_steps / 12);
    const level = @reduce(.Add, c.level * weights);
    for (out, 0..) |*o, i| o.* = d.decibels(response(&filter, 40 * @exp2(9 * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, out.len)))))) + level;
}

corners: Corners = undefined,
cube: ?Cube = null,
reso: f32 = 0,
filters: [parts]d.Svf = @splat(.{}),
setups: [parts]d.Svf.Setup = @splat(.{}),
gain: f32 = 1,
gain_to: f32 = 1,
lfo: d.Lfo = .{},
base: [3]f32 = @splat(0),
place: [3]f32 = @splat(0),
move: usize = 0,
amount: f32 = 0,
shift: f32 = 0,
out: f32 = 1,
turn: u8 = 0,
rate: f32 = 48000,
fresh: bool = true,
/// Where the point is, for the panel.
shown: [3]std.atomic.Value(u32) = @splat(.init(0)),
/// How often the filter follows the point.
const pace = 16;

pub fn begin(s: *Geode, p: Reader(info.params), c: *const Clock) void {
    const cube: Cube = @fromBackingInt(@intCast(p.pick("CUBE")));
    const reso = p.part("RESO");
    if (s.cube != cube or s.reso != reso) s.corners = .init(cube, reso);
    s.cube = cube;
    s.reso = reso;
    s.base = .{ p.part("X"), p.part("Y"), p.part("Z") };
    s.shift = p.get("FREQ") / 12;
    s.move = p.pick("MOVE");
    s.amount = p.part("AMOUNT");
    s.lfo.begin(c, p.get("RATE HZ"), p.pick("SYNC"));
    s.out = p.gain("OUT DB");
    s.rate = c.rate;
    for (&s.shown, s.place) |*to, v| to.store(@bitCast(v), .monotonic);
}
/// Where the movement has brought the point, from -1 to 1 on each side.
fn wander(s: *const Geode) [3]f32 {
    return switch (s.move) {
        1 => .{ s.lfo.at(0, 0), s.lfo.at(0, 0.25), 0 },
        2 => blk: {
            // Z takes three rounds for one way up and down.
            const x = (@as(f64, @floatFromInt(s.lfo.cycle % 3)) + s.lfo.phase) / 3;
            break :blk .{ s.lfo.at(0, 0), s.lfo.at(0, 0.25), @floatCast(@sin(std.math.tau * x)) };
        },
        3 => blk: {
            // Along the edges, so that each corner comes once in a round.
            const order = [8]u3{ 0, 1, 3, 2, 6, 7, 5, 4 };
            const x: f32 = @floatCast(@min(7.9999, s.lfo.phase * 8));
            const k: usize = @intFromFloat(x);
            const t = std.math.clamp((x - @floor(x)) * 2 - 1, 0, 1);
            var o: [3]f32 = undefined;
            for (&o, 0..) |*v, axis| {
                const a: f32 = if (order[k] >> @intCast(axis) & 1 != 0) 1 else -1;
                const b: f32 = if (order[(k + 1) % 8] >> @intCast(axis) & 1 != 0) 1 else -1;
                v.* = a + (b - a) * t;
            }
            break :blk o;
        },
        4 => .{ s.lfo.at(6, 0), -s.lfo.at(6, 0.41), s.lfo.at(6, 0.73) * 0.9 },
        else => @splat(0),
    };
}
fn follow(s: *Geode, cv: f32) void {
    const off = s.wander();
    for (&s.place, s.base, off, 0..) |*v, b, o, axis| {
        const goal = std.math.clamp(b + 0.5 * s.amount * o + (if (axis == 0) cv else 0), 0, 1);
        v.* = if (s.fresh) goal else v.* + (goal - v.*) * 0.3;
    }
    const weights = weigh(s.place);
    const filter = s.corners.blend(weights, s.shift);
    for (&s.setups, filter) |*to, p| {
        const g = @tan(std.math.pi * std.math.clamp(p[0], 5, s.rate * 0.45) / s.rate);
        const a1 = 1 / (1 + g * (g + p[1]));
        to.* = .{ .a1 = a1, .a2 = g * a1, .a3 = g * g * a1, .m0 = p[2], .m1 = p[3], .m2 = p[4] };
    }
    s.gain_to = d.linear(@reduce(.Add, s.corners.level * weights)) * s.out;
    if (s.fresh) s.gain = s.gain_to;
    s.fresh = false;
}
pub fn tick(s: *Geode, x: Pair, _: Pair, cv: f32) Pair {
    if (s.turn == 0) s.follow(cv);
    s.turn = (s.turn + 1) % pace;
    s.lfo.next();
    s.gain += (s.gain_to - s.gain) * 0.01;
    var y = x;
    for (&s.filters, &s.setups) |*f, *setup| y = f.tick(setup, y);
    y *= both(s.gain);
    // A tone that meets a peak would be far too loud, so it bends above the full level.
    const over = @max(both(0), @abs(y) - both(1));
    const held = both(1) + d.tanh(over);
    return @select(f32, over > both(0), @select(f32, y < both(0), -held, held), y);
}
