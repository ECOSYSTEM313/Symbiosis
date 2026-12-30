//! Spectral Freeze: works on the sound as a thousand narrow bands. **FREEZE** holds the
//! spectrum of one moment and lets every band go on turning at the pace that it
//! had, so the moment stands still without a loop. **BLUR** makes each band rise
//! and fall slowly, and **SMEAR** spreads it to its neighbours. Behind that is an
//! echo in which every band has a time of its own.
const std = @import("std");
const d = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Hoarfrost = @This();
const bins = spectrum.bins;

pub const Curve = enum {
    level,
    rising,
    falling,
    wave,
    scatter,
    pub const names = [_][]const u8{ "Level", "Rising", "Falling", "Wave", "Scatter" };
    /// How much later or earlier a band comes, from -1 to 1. `x` goes from the
    /// lowest one to the highest in octaves.
    pub fn at(c: Curve, x: f32) f32 {
        return switch (c) {
            .level => 0,
            .rising => 2 * x - 1,
            .falling => 1 - 2 * x,
            .wave => @sin(std.math.tau * 3 * x),
            .scatter => blk: {
                var n = @as(u32, @intFromFloat(@max(0, x) * 24)) *% 0x9e3779b9 +% 0x7f4a7c15;
                n = (n ^ n >> 15) *% 0x2c1b3c6d;
                n ^= n >> 12;
                break :blk @as(f32, @floatFromInt(n >> 8)) / 8388608 - 1;
            },
        };
    }
};
const longest: f32 = 3;

pub const info = d.Info{ .name = "Spectral Freeze", .what = "Spectral freeze", .words = "spectrum freeze blur smear delay fft pad ambient hold paulstretch", .cv = "Freeze", .whole = true, .mix = 60, .params = &.{
    d.toggle("FREEZE", false),          d.knob("BLUR", 45),                 d.knob("SMEAR", 0),
    d.knob("DRIFT", 15),                d.knob("ECHO", 0),                  d.choice("SYNC", &d.sync_names, 0),
    d.curved("TIME MS", 20, 1500, 400), d.choice("CURVE", &Curve.names, 1), d.knob("SPREAD", 50),
    d.range("FEEDBACK", 0, 95, 50),     d.tenths("OUT DB", -240, 240, 0),
} };

const Cell = struct { re: Pair, im: Pair };

stream: *spectrum.Stream,
ring: []Cell,
rows: usize,
row: usize = 0,
frozen: bool = false,
switched: bool = false,
held: bool = false,
follow: f32 = 1,
blur: bool = false,
smear: f32 = 1,
drift: f32 = 0,
echo: f32 = 0,
feedback: f32 = 0,
out: f32 = 1,
noise: d.Noise = .{ .state = 0x1ce },
/// Per band: how strong it is, where it stands in its turn, and how far it turns
/// from one spectrum to the next.
strength: [bins]Pair = @splat(both(0)),
place: [bins]Cell = @splat(.{ .re = both(1), .im = both(0) }),
turn: [bins]Cell = @splat(.{ .re = both(1), .im = both(0) }),
before: [bins]Cell = @splat(.{ .re = both(1), .im = both(0) }),
/// How many spectra ago each band is heard again.
lates: [bins]u16 = @splat(1),
key: [4]f32 = @splat(-1),

pub fn init(alloc: std.mem.Allocator, rate: f32) !Hoarfrost {
    const rows: usize = @intFromFloat(@ceil(longest * rate / spectrum.hop) + 2);
    const ring = try alloc.alloc(Cell, rows * bins);
    errdefer alloc.free(ring);
    @memset(ring, .{ .re = both(0), .im = both(0) });
    return .{ .stream = try .create(alloc), .ring = ring, .rows = rows };
}
pub fn deinit(s: *Hoarfrost, alloc: std.mem.Allocator) void {
    alloc.destroy(s.stream);
    alloc.free(s.ring);
}
pub fn begin(s: *Hoarfrost, p: Reader(info.params), c: *const Clock) void {
    s.switched = p.on("FREEZE");
    const blur = p.part("BLUR");
    s.blur = blur > 0;
    // From 30 ms to 8 seconds.
    s.follow = if (s.blur) d.reach(30 * std.math.pow(f32, 266, blur), c.rate / spectrum.hop) else 1;
    s.smear = @exp2(p.part("SMEAR") * p.part("SMEAR") * 1.5);
    s.drift = p.part("DRIFT");
    s.echo = p.part("ECHO");
    s.feedback = p.part("FEEDBACK");
    s.out = p.gain("OUT DB");
    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
    while (seconds > longest / 2) seconds /= 2;
    const key = [4]f32{ seconds, @floatFromInt(p.pick("CURVE")), p.part("SPREAD"), c.rate };
    if (std.mem.eql(f32, &key, &s.key)) return;
    s.key = key;
    const curve: Curve = @fromBackingInt(@intCast(p.pick("CURVE")));
    for (&s.lates, 0..) |*l, k| {
        const x = std.math.clamp(std.math.log2(@max(1, spectrum.hertz(k, c.rate) / 60)) / 8.2, 0, 1);
        const wanted = seconds * (1 + key[2] * curve.at(x)) * c.rate / spectrum.hop;
        l.* = @intFromFloat(std.math.clamp(@round(wanted), 1, @as(f32, @floatFromInt(s.rows - 1))));
    }
}
fn times(a: Cell, b: Cell) Cell {
    return .{ .re = a.re * b.re - a.im * b.im, .im = a.re * b.im + a.im * b.re };
}
/// As long as 1, or `other` if there is nothing to go by.
fn unit(a: Cell, other: Cell) Cell {
    const m = @sqrt(a.re * a.re + a.im * a.im);
    const some = m > both(1e-9);
    const by = both(1) / @max(m, both(1e-9));
    return .{ .re = @select(f32, some, a.re * by, other.re), .im = @select(f32, some, a.im * by, other.im) };
}
fn change(s: *Hoarfrost, b: *spectrum.Bins, _: *const spectrum.Bins) void {
    const freeze = s.switched or s.held;
    if (freeze or s.blur or s.smear > 1.001) s.still(b, freeze) else for (&s.before, b.re, b.im) |*was, re, im| {
        // Where each band stood, in case that it has to go on by itself next.
        was.* = unit(.{ .re = re, .im = im }, .{ .re = both(1), .im = both(0) });
    }
    s.frozen = freeze;
    const now = s.ring[s.row * bins ..][0..bins];
    const heard = both(s.echo);
    const back = both(s.feedback);
    for (now, &b.re, &b.im, s.lates, 0..) |*cell, *re, *im, late, k| {
        const old = s.ring[((s.row + s.rows - late) % s.rows) * bins + k];
        // The echoes go through nothing that could make them louder.
        cell.* = .{ .re = re.* + old.re * back, .im = im.* + old.im * back };
        re.* += old.re * heard;
        im.* += old.im * heard;
    }
    s.row = (s.row + 1) % s.rows;
}
fn still(s: *Hoarfrost, b: *spectrum.Bins, freeze: bool) void {
    for (0..bins) |k| {
        const x = Cell{ .re = b.re[k], .im = b.im[k] };
        const m = @sqrt(x.re * x.re + x.im * x.im);
        const straight = Cell{ .re = both(1), .im = both(0) };
        const here = unit(x, straight);
        if (!(freeze and s.frozen)) {
            // How far this band has turned since the last spectrum.
            const was = s.before[k];
            const moved = unit(times(here, .{ .re = was.re, .im = -was.im }), straight);
            const near = s.strength[k] + (m - s.strength[k]) * both(if (freeze) 1 else s.follow);
            // While the sound itself is there, it says where the band stands.
            const led = m >= near * both(0.5);
            const on = times(s.place[k], s.turn[k]);
            s.place[k] = .{ .re = @select(f32, led, here.re, on.re), .im = @select(f32, led, here.im, on.im) };
            s.turn[k] = .{ .re = @select(f32, led, moved.re, s.turn[k].re), .im = @select(f32, led, moved.im, s.turn[k].im) };
            s.strength[k] = near;
        } else {
            const jump = s.noise.pair() * both(s.drift * s.drift * 1.2);
            s.place[k] = times(s.place[k], times(s.turn[k], .{ .re = both(1), .im = jump }));
        }
        s.place[k] = unit(s.place[k], straight);
        s.before[k] = here;
    }
    if (s.smear > 1.001) {
        var powers: [bins]f32 = undefined;
        for (0..2) |side| {
            for (&powers, &s.strength) |*p, v| {
                const pair: [2]f32 = v;
                p.* = pair[side] * pair[side];
            }
            var wide: [bins]f32 = undefined;
            spectrum.around(&powers, s.smear, &wide);
            for (&wide, 0..) |w, k| {
                const pl: [2]f32 = s.place[k].re;
                const pi: [2]f32 = s.place[k].im;
                const g = @sqrt(@max(0, w));
                var re: [2]f32 = b.re[k];
                var im: [2]f32 = b.im[k];
                re[side] = pl[side] * g;
                im[side] = pi[side] * g;
                b.re[k] = re;
                b.im[k] = im;
            }
        }
    } else for (0..bins) |k| {
        b.re[k] = s.place[k].re * s.strength[k];
        b.im[k] = s.place[k].im * s.strength[k];
    }
}
pub fn tick(s: *Hoarfrost, x: Pair, _: Pair, cv: f32) Pair {
    s.held = cv >= 0.5;
    return s.stream.tick(x, both(0), false, s, change) * both(s.out);
}
pub fn dry(s: *const Hoarfrost, _: Pair) Pair {
    return s.stream.dry();
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return spectrum.delay;
}
