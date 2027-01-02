//! Spectral Freeze: works on the sound as a thousand narrow bands. **FREEZE** holds the
//! spectrum of one moment and lets every band go on turning at the pace that it
//! had, so the moment stands still without a loop. **BLUR** makes each band rise
//! and fall slowly, and **SMEAR** spreads it to its neighbours. Behind that is an
//! echo in which every band has a time of its own. A final, optional bank
//! of rotating harmonic modes lets a hit ring at a chromatic pitch.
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

pub const mix_index = 11;
pub const info = d.Info{ .name = "Spectral Freeze", .what = "Spectral freeze", .words = "spectrum freeze blur smear delay fft pad ambient stretch chromatic tuned spectral resonator harmonic", .cv = "Freeze", .whole = true, .mix = 60, .params = &.{
    d.toggle("FREEZE", false),          d.knob("BLUR", 45),                 d.knob("SMEAR", 0),
    d.knob("DRIFT", 15),                d.knob("ECHO", 0),                  d.choice("SYNC", &d.sync_names, 0),
    d.curved("TIME MS", 20, 1500, 400), d.choice("CURVE", &Curve.names, 1), d.knob("SPREAD", 50),
    d.range("FEEDBACK", 0, 95, 50),     d.tenths("OUT DB", -240, 240, 0),   d.knob("MIX", 60),
    d.knob("RESONATE", 0),              d.range("MIDI NOTE", 36, 96, 57),   d.curved("RING MS", 60, 8000, 1200),
    d.knob("DAMPING", 35),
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
resonator: Resonator = .{},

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
    s.resonator.configure(p, c.rate);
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
    // After the echo tap. The resonant tail never feeds the delay.
    if (s.resonator.wet > 0) s.resonator.process(b);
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

/// A harmonic occupies a small, disjoint set of bins. Projecting onto the
/// windowed sinusoid and back with the same unit vector bounds the gain.
/// The pole rotates at the exact note frequency rather than at a bin centre.
const Resonator = struct {
    const count = 32;
    const zero = Cell{ .re = both(0), .im = both(0) };
    const Mode = struct {
        first: usize,
        width: usize,
        weight: [5]f32,
        pole: Cell,
        drive: f32,
        state: Cell,
    };
    modes: [count]Mode = undefined,
    used: usize = 0,
    wet: f32 = 0,
    tuning: [4]f32 = @splat(0),

    fn configure(r: *Resonator, p: Reader(info.params), rate: f32) void {
        r.wet = p.part("RESONATE");
        if (r.wet == 0) {
            // Invalidating the count discards every tail, including after
            // a brief bypass while the input is silent.
            r.used = 0;
            return;
        }
        const setting = [4]f32{ @round(p.get("MIDI NOTE")), p.get("RING MS"), p.part("DAMPING"), rate };
        if (r.used != 0 and std.mem.eql(f32, &setting, &r.tuning)) return;
        const old = r.used;
        r.tuning = setting;
        r.used = 0;
        const spacing = 440 * @exp2((setting[0] - 69) / 12) * spectrum.size / rate;
        const loss = @log(@as(f32, 1000)) * spectrum.hop * 1000 / (rate * setting[1]);
        var start: usize = 1;
        for (&r.modes, 0..) |*m, i| {
            const harmonic: f32 = @floatFromInt(i + 1);
            const centre = spacing * harmonic;
            if (centre >= bins - 1) break;
            const nearest: usize = @intFromFloat(@round(centre));
            const lo = @max(start, nearest -| 2, @as(usize, @intFromFloat(@ceil(centre - spacing * 0.5))));
            const hi = @min(bins - 1, nearest + 3, @max(if (i == 0) @as(usize, 2) else 0, @as(usize, @intFromFloat(@ceil(centre + spacing * 0.5)))));
            const angle = std.math.tau * centre * (spectrum.hop / @as(f32, spectrum.size));
            const damping = 1 + setting[2] * (harmonic - 1) * 0.5;
            const radius = @exp(-loss * damping);
            const tail = if (i < old and hi > lo) m.state else zero;
            m.* = .{
                .first = lo,
                .width = hi -| lo,
                .weight = @splat(0),
                .pole = .{ .re = both(radius * @cos(angle)), .im = both(radius * @sin(angle)) },
                .drive = (1 - radius) / @sqrt(damping),
                .state = tail,
            };
            r.used += 1;
            if (hi <= lo) continue;
            start = hi;
            // The sine window's transform about the middle of the frame is
            // proportional to cos(pi*x)/(1-4*x²), including its ±1/2 limits.
            // Moving the origin back to the frame start alternates the sign.
            var power: f32 = 0;
            for (m.weight[0..m.width], lo..) |*w, k| {
                const x = centre - @as(f32, @floatFromInt(k));
                const den = 1 - 4 * x * x;
                const amp = if (@abs(den) < 0.0001) @as(f32, std.math.pi) / 4 else @cos(std.math.pi * x) / den;
                w.* = if (k % 2 == 0) amp else -amp;
                power += w.* * w.*;
            }
            const norm = 1 / @sqrt(@max(power, 1e-12));
            for (m.weight[0..m.width]) |*w| w.* *= norm;
        }
    }

    fn process(r: *Resonator, b: *spectrum.Bins) void {
        for (r.modes[0..r.used]) |*m| {
            if (m.width == 0) continue;
            var x = zero;
            for (m.weight[0..m.width], m.first..) |w, k| {
                x.re += b.re[k] * both(w);
                x.im += b.im[k] * both(w);
            }
            const tail = times(m.state, m.pole);
            const re = tail.re + x.re * both(m.drive);
            const im = tail.im + x.im * both(m.drive);
            const alive = @abs(re) + @abs(im) > both(1e-14);
            m.state = .{ .re = @select(f32, alive, re, both(0)), .im = @select(f32, alive, im, both(0)) };
        }
        const pass = both(1 - r.wet);
        for (&b.re, &b.im) |*re, *im| {
            re.* *= pass;
            im.* *= pass;
        }
        for (r.modes[0..r.used]) |*m| {
            for (m.weight[0..m.width], m.first..) |w, k| {
                b.re[k] += m.state.re * both(w * r.wet);
                b.im[k] += m.state.im * both(w * r.wet);
            }
        }
    }
};
