//! Passive EQ: an EQ without an amplifier in it, only resistors, capacitors and a
//! coil, solved together. Everything first loses some 21 dB, and lifting a band
//! means losing less of it. So the knobs pull on each other: lifting and cutting
//! the bass at once does not cancel, but leaves a lift with a dip above it, which
//! is what such an EQ is loved for. The network is laid out like the tube
//! program equalizers of the 1950s, with values of our own. Between its two ends is
//! a bell that gets narrower the further it is turned.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Sandstone = @This();

pub const lows = [_]f32{ 20, 30, 60, 100, 200 };
pub const highs = [_]f32{ 3000, 4000, 5000, 8000, 10000, 12000, 16000 };
pub const tops = [_]f32{ 5000, 10000, 20000 };

pub const info = d.Info{ .name = "Passive EQ", .what = "Passive EQ", .words = "pultec eqp-1a tube program equalizer passive bass boost cut trick proportional q", .params = &.{
    d.choice("LOW HZ", &.{ "20", "30", "60", "100", "200" }, 2), d.knob("LOW LIFT", 0),            d.knob("LOW CUT", 0),
    d.curved("MID HZ", 150, 7000, 700),                          d.tenths("MID DB", -120, 120, 0), d.choice("HIGH HZ", &.{ "3 k", "4 k", "5 k", "8 k", "10 k", "12 k", "16 k" }, 4),
    d.knob("HI LIFT", 0),                                        d.knob("WIDTH", 50),              d.choice("TOP HZ", &.{ "5 k", "10 k", "20 k" }, 1),
    d.knob("TOP CUT", 0),                                        d.tenths("OUT DB", -240, 240, 0),
} };

/// How the knobs stand, from 0 to 1.
pub const Knobs = struct { low: f32 = 60, low_lift: f32 = 0, low_cut: f32 = 0, high: f32 = 10000, high_lift: f32 = 0, width: f32 = 0.5, top: f32 = 10000, top_cut: f32 = 0 };

pub const Network = struct {
    /// From the input and the five parts that remember: what comes out, and the
    /// voltage across each of the five.
    table: [parts + 1][parts + 1]f32 = @splat(@splat(0)),
    conductance: [parts]f32 = @splat(0),
    /// What each part remembers, as a current beside it.
    held: [parts]Pair = @splat(both(0)),
    const parts = 5;
    const coil = 1;
    const points = 9;
    const ground = points;
    /// The ends of each: the capacitor and the coil that lift the highs, the
    /// capacitors that cut and lift the lows, and the one that cuts the top.
    const ends = [parts][2]usize{ .{ 1, 2 }, .{ 2, 3 }, .{ 4, 5 }, .{ 5, 6 }, .{ 7, ground } };
    const output = 5;
    const series: f64 = 10000;
    const foot: f64 = 1000;
    const source: f64 = 600;
    /// What is lost with all knobs down.
    const loss = foot / (series + foot + source);

    pub fn set(s: *Network, k: Knobs, rate: f64) void {
        var g: [points][points + parts + 1]f64 = @splat(@splat(0));
        const join = struct {
            fn f(m: *[points][points + parts + 1]f64, a: usize, b: usize, siemens: f64) void {
                if (a < points) m[a][a] += siemens;
                if (b < points) m[b][b] += siemens;
                if (a < points and b < points) {
                    m[a][b] -= siemens;
                    m[b][a] -= siemens;
                }
            }
        }.f;
        const ohm = struct {
            fn f(m: *[points][points + parts + 1]f64, a: usize, b: usize, r: f64) void {
                join(m, a, b, 1 / @max(r, 1));
            }
        }.f;
        // The points: 0 behind the source, 1 behind the width knob, 2 between
        // capacitor and coil, 3 the wiper of the high lift, 4 behind the row of
        // resistors, 5 the output, 6 the foot, 7 behind the knob of the top cut.
        ohm(&g, 0, ground, source);
        ohm(&g, 0, 1, 200 + 6000 * @as(f64, k.width) * k.width);
        // The far end of the wiper is where the lift is whole.
        const lift = @as(f64, k.high_lift);
        ohm(&g, 0, 3, series * (1 - (1 - lift) * (1 - lift)) + 1);
        ohm(&g, 3, 4, series * (1 - lift) * (1 - lift) + 1);
        ohm(&g, 4, 5, 100000 * std.math.pow(f64, k.low_cut, 2.5) + 1);
        ohm(&g, 5, 6, 10000 * std.math.pow(f64, k.low_lift, 1.7) + 1);
        ohm(&g, 6, ground, foot);
        // Turned down, it is as good as not there.
        const cut = @as(f64, k.top_cut);
        ohm(&g, 5, 7, if (cut <= 0) 1e9 else 120 + 3000 * (1 - cut) * (1 - cut) / cut);
        // Nothing hangs here.
        ohm(&g, 8, ground, 1);
        // A place that the bend of the frequencies does not move.
        const bent = struct {
            fn f(hz: f64, r: f64) f64 {
                const w = std.math.pi * @min(hz, 0.45 * r) / r;
                return 1 / @tan(w);
            }
        }.f;
        // As large as this against a current at the frequency of the coil.
        const wave = 2500.0;
        const at = bent(k.high, rate);
        const tau = std.math.tau;
        const low = @as(f64, k.low);
        const siemens = [parts]f64{
            at / wave,
            1 / (at * wave),
            // The cut reaches further up than the lift, which leaves the dip.
            2 * rate / (tau * (series + foot + source) * low * 8),
            2 * rate / (tau * foot * low * 3),
            // Half of the level is gone a little below the place that is named.
            2 * bent(k.top, rate) / foot,
        };
        for (&s.conductance, siemens, ends) |*c, x, e| {
            c.* = @floatCast(x);
            join(&g, e[0], e[1], x);
        }
        g[0][points] = 1 / source;
        for (ends, 1..) |e, i| {
            if (e[0] < points) g[e[0]][points + i] += 1;
            if (e[1] < points) g[e[1]][points + i] -= 1;
        }
        for (0..points) |col| {
            const pivot = g[col][col];
            for (col..points + parts + 1) |i| g[col][i] /= pivot;
            for (0..points) |row| {
                const f = g[row][col];
                if (row == col or f == 0) continue;
                for (col..points + parts + 1) |i| g[row][i] -= f * g[col][i];
            }
        }
        for (0..parts + 1) |from| {
            s.table[0][from] = @floatCast(g[output][points + from] / loss);
            for (ends, 1..) |e, i| {
                const a = g[e[0]][points + from];
                const b = if (e[1] < points) g[e[1]][points + from] else 0;
                s.table[i][from] = @floatCast(a - b);
            }
        }
    }
    pub fn tick(s: *Network, x: Pair) Pair {
        var out: [parts + 1]Pair = undefined;
        for (&out, &s.table) |*y, *row| {
            y.* = x * both(row[0]);
            for (row[1..], s.held) |a, b| y.* += both(a) * b;
        }
        for (&s.held, s.conductance, out[1..], 0..) |*h, g, v, i| {
            // A capacitor keeps its voltage and a coil its current.
            h.* = if (i == coil) h.* - v * both(2 * g) else v * both(2 * g) - h.*;
        }
        return out[0];
    }
};

network: Network = .{},
knobs: ?Knobs = null,
bell: d.Svf = .{},
setup: d.Svf.Setup = .{},
out: f32 = 1,

fn narrow(db: f32) f32 {
    return 0.5 + 2 * @min(1, @abs(db) / 12);
}
pub fn begin(s: *Sandstone, p: Reader(info.params), c: *const Clock) void {
    const now = Knobs{ .low = lows[p.pick("LOW HZ")], .low_lift = p.part("LOW LIFT"), .low_cut = p.part("LOW CUT"), .high = highs[p.pick("HIGH HZ")], .high_lift = p.part("HI LIFT"), .width = p.part("WIDTH"), .top = tops[p.pick("TOP HZ")], .top_cut = p.part("TOP CUT") };
    if (s.knobs == null or !std.meta.eql(s.knobs.?, now)) s.network.set(now, c.rate);
    s.knobs = now;
    s.setup = .init(.bell, p.get("MID HZ"), narrow(p.get("MID DB")), p.get("MID DB"), c.rate);
    s.out = p.gain("OUT DB");
}
pub fn tick(s: *Sandstone, x: Pair, _: Pair, _: f32) Pair {
    return s.bell.tick(&s.setup, s.network.tick(x)) * both(s.out);
}
/// What it does to a click, for the picture on its panel.
pub fn impulse(k: Knobs, mid_hz: f32, mid_db: f32, rate: f32, out: []f32) void {
    var n = Network{};
    n.set(k, rate);
    var bell = d.Svf{};
    const setup = d.Svf.Setup.init(.bell, mid_hz, narrow(mid_db), mid_db, rate);
    for (out, 0..) |*y, i| y.* = bell.tick(&setup, n.tick(both(if (i == 0) 1 else 0)))[0];
}
