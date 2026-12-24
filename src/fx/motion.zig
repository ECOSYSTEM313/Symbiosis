//! Effects that move: auto pan, chorus, phaser and flanger, frequency shifter.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;

fn rate_hz(name: []const u8, initial: i32) d.Param {
    return .{ .name = name, .min = 1, .max = 4000, .initial = initial, .log = true, .digits = 2 };
}

pub const AutoPan = struct {
    lfo: d.Lfo = .{},
    shape: usize = 0,
    amount: f32 = 0,
    apart: f32 = 0,
    offset: f32 = 0,
    gain: Pair = both(1),
    soft: f32 = 1,
    pub const info = Info{
        .name = "Auto pan",
        .cv = "Amount",
        .params = &.{
            d.knob("AMOUNT", 60),          rate_hz("RATE HZ", 100),      d.choice("SYNC", &d.sync_names, 0), d.choice("SHAPE", &d.shapes, 0),
            // Half a cycle apart it pans, together it is a tremolo.
            d.range("PHASE", 0, 360, 180), d.range("OFFSET", 0, 360, 0),
        },
    };
    pub fn begin(s: *AutoPan, p: Reader(info.params), c: *const Clock) void {
        s.amount = p.part("AMOUNT");
        s.shape = p.pick("SHAPE");
        s.apart = p.get("PHASE") / 360;
        s.offset = p.get("OFFSET") / 360;
        s.soft = d.reach(0.7, c.rate);
        s.lfo.begin(c, p.get("RATE HZ"), p.pick("SYNC"));
    }
    pub fn tick(s: *AutoPan, x: Pair, _: Pair, cv: f32) Pair {
        const amount = std.math.clamp(s.amount + cv, 0, 1);
        const wave = Pair{ s.lfo.at(s.shape, s.offset), s.lfo.at(s.shape, s.offset + s.apart) };
        s.lfo.next();
        // Edges are rounded, for a square would click.
        s.gain += (both(1) - (both(1) - wave) * both(0.5 * amount) - s.gain) * both(s.soft);
        return x * s.gain;
    }
};

pub const Chorus = struct {
    line: d.Line,
    kind: usize = 0,
    phase: f32 = 0,
    step: f32 = 0,
    base: f32 = 0,
    depth: f32 = 0,
    feedback: f32 = 0,
    width: f32 = 1,
    warmth: f32 = 0,
    cut: d.Svf = .{},
    cut_setup: d.Svf.Setup = .{},
    last: Pair = both(0),
    pub const info = Info{ .name = "Chorus", .cv = "Depth", .mix = 50, .params = &.{
        d.choice("MODE", &.{ "Chorus", "Ensemble", "Vibrato" }, 0), rate_hz("RATE HZ", 80),        d.knob("DEPTH", 45),
        d.knob("FEEDBACK", 0),                                      d.range("WIDTH", 0, 200, 100), d.curved("LOW CUT", 20, 2000, 20),
        d.knob("WARMTH", 0),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Chorus {
        return .{ .line = try .init(alloc, rate * 0.05) };
    }
    pub fn deinit(s: *Chorus, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
    }
    pub fn begin(s: *Chorus, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("MODE");
        s.step = p.get("RATE HZ") / c.rate;
        s.base = ([_]f32{ 0.009, 0.013, 0.006 })[s.kind] * c.rate;
        // Slow waves reach further, so that the pitch bends about as much.
        const bend = 0.0045 * @min(1, 0.8 / @sqrt(@max(0.05, p.get("RATE HZ"))));
        s.depth = p.part("DEPTH") * bend * c.rate;
        s.feedback = p.part("FEEDBACK") * 0.9;
        s.width = p.part("WIDTH");
        s.warmth = p.part("WARMTH");
        s.cut_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    }
    fn wave(phase: f32) f32 {
        return @sin(std.math.tau * phase);
    }
    pub fn tick(s: *Chorus, in: Pair, _: Pair, cv: f32) Pair {
        const x = s.cut.tick(&s.cut_setup, in);
        s.line.push(x + d.tanh(s.last) * both(s.feedback));
        s.phase += s.step;
        s.phase -= @floor(s.phase);
        const depth = @max(0, @min(s.base - 2, s.depth * (1 + cv * 2)));
        var y: Pair = undefined;
        switch (s.kind) {
            0 => {
                const a = s.line.apart(both(s.base) + Pair{ wave(s.phase), wave(s.phase + 0.25) } * both(depth));
                const b = s.line.apart(both(s.base * 1.7) + Pair{ wave(s.phase + 0.5), wave(s.phase + 0.75) } * both(depth));
                y = (a + b) * both(0.7);
            },
            1 => {
                // Three voices a third of a cycle apart, with a quick shiver on
                // top, as in string machines.
                y = both(0);
                for (0..3) |k| {
                    const at = @as(f32, @floatFromInt(k)) / 3;
                    const v = s.line.smooth(s.base + depth * (0.85 * wave(s.phase + at) + 0.15 * wave(@mod(s.phase * 7, 1) + at)));
                    const pan = [_]Pair{ .{ 1, 0.3 }, .{ 0.7, 0.7 }, .{ 0.3, 1 } };
                    y += v * pan[k] * both(0.8);
                }
            },
            else => y = s.line.smooth(s.base + depth * wave(s.phase)),
        }
        s.last = y;
        if (s.warmth > 0) y = d.tanh(y * both(1 + 3 * s.warmth)) * both(1 / (1 + 1.6 * s.warmth));
        return d.widen(y, s.width);
    }
};

pub const Phaser = struct {
    line: d.Line,
    lfo: d.Lfo = .{},
    states: [most]Pair = @splat(both(0)),
    turns: [most]Pair = @splat(both(0)),
    stages: usize = 4,
    kind: usize = 0,
    count: u32 = 0,
    center: f32 = 10,
    spread: f32 = 0,
    depth: f32 = 0,
    shape: usize = 0,
    apart: f32 = 0,
    feedback: f32 = 0,
    time: f32 = 100,
    last: Pair = both(0),
    rate: f32 = 48000,
    follow: f32 = 1,
    env: f32 = 0,
    reach: f32 = 0,
    wave: Pair = both(0),
    const most = 24;
    pub const info = Info{ .name = "Phaser", .cv = "Sweep", .mix = 50, .params = &.{
        d.choice("MODE", &.{ "Phaser", "Flanger" }, 0), d.range("NOTCHES", 1, most / 2, 3), d.curved("CENTER", 50, 10000, 900),
        d.knob("SPREAD", 30),                           d.fine("TIME MS", 1, 500, 25),      d.range("FEEDBACK", -100, 100, 30),
        d.knob("DEPTH", 60),                            rate_hz("RATE HZ", 30),             d.choice("SYNC", &d.sync_names, 0),
        d.choice("SHAPE", &d.shapes, 1),                d.range("PHASE", 0, 360, 90),       d.range("ENV AMT", -100, 100, 0),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Phaser {
        return .{ .line = try .init(alloc, rate * 0.11) };
    }
    pub fn deinit(s: *Phaser, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
    }
    pub fn begin(s: *Phaser, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        s.kind = p.pick("MODE");
        s.stages = 2 * std.math.clamp(p.pick("NOTCHES"), 1, most / 2);
        s.center = @log2(p.get("CENTER"));
        s.spread = p.part("SPREAD") * 5;
        s.depth = p.part("DEPTH");
        s.shape = p.pick("SHAPE");
        s.apart = p.get("PHASE") / 360;
        s.feedback = p.part("FEEDBACK") * 0.95;
        s.time += (p.get("TIME MS") * c.rate / 1000 - s.time) * 0.2;
        s.reach = p.part("ENV AMT") * 3;
        s.follow = d.reach(60, c.rate);
        s.lfo.begin(c, p.get("RATE HZ"), p.pick("SYNC"));
        s.count = 0;
    }
    pub fn tick(s: *Phaser, x: Pair, _: Pair, cv: f32) Pair {
        s.env += (@min(1, d.loudest(x)) - s.env) * s.follow;
        const target = Pair{ s.lfo.at(s.shape, 0), s.lfo.at(s.shape, s.apart) } * both(s.depth) + both(cv + s.env * s.reach);
        s.lfo.next();
        s.wave += (target - s.wave) * both(0.02);
        const in = x + d.tanh(s.last) * both(s.feedback);
        if (s.kind == 1) {
            s.line.push(in);
            const y = s.line.apart(@max(both(1), both(s.time) * (both(1) + d.limit(s.wave, 0.98))));
            s.last = y;
            return y;
        }
        if (s.count % 8 == 0) for (s.turns[0..s.stages], 0..) |*a, i| {
            const at = @as(f32, @floatFromInt(i / 2)) / @as(f32, @floatFromInt(@max(1, s.stages / 2 - 1))) - 0.5;
            inline for (0..2) |ch| {
                const hz = @exp2(std.math.clamp(s.center + s.wave[ch] * 2.5 + at * s.spread, 3, 14.2));
                const t = @tan(std.math.pi * hz / s.rate);
                a[ch] = (t - 1) / (t + 1);
            }
        };
        s.count +%= 1;
        var y = in;
        for (s.states[0..s.stages], s.turns[0..s.stages]) |*z, a| {
            const v = a * y + z.*;
            z.* = y - a * v;
            y = v;
        }
        s.last = y;
        return y;
    }
};

/// Moves every overtone by the same number of hertz, or multiplies with a tone.
pub const Shifter = struct {
    one: [4][2]Pair = @splat(@splat(both(0))),
    one_out: [4][2]Pair = @splat(@splat(both(0))),
    two: [4][2]Pair = @splat(@splat(both(0))),
    two_out: [4][2]Pair = @splat(@splat(both(0))),
    held: Pair = both(0),
    phase: f64 = 0,
    line: d.Line,
    kind: usize = 0,
    hz: f32 = 0,
    rate: f32 = 48000,
    wide: bool = false,
    feedback: f32 = 0,
    time: f32 = 1,
    pub const info = Info{ .name = "Freq shifter", .cv = "Freq", .mix = 100, .params = &.{
        d.choice("MODE", &.{ "Shift", "Ring" }, 0), d.range("FREQ", -5000, 5000, 0), d.tenths("FINE HZ", -500, 500, 20),
        d.toggle("WIDE", false),                    d.range("FEEDBACK", 0, 95, 0),   d.curved("TIME MS", 1, 1000, 60),
    } };
    const first = [4]f32{ 0.6923878, 0.9360654322959, 0.9882295226860, 0.9987488452737 };
    const second = [4]f32{ 0.4021921162426, 0.8561710882420, 0.9722909545651, 0.9952884791278 };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Shifter {
        return .{ .line = try .init(alloc, rate * 1.02) };
    }
    pub fn deinit(s: *Shifter, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
    }
    pub fn begin(s: *Shifter, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("MODE");
        s.hz = p.get("FREQ") + p.get("FINE HZ");
        s.rate = c.rate;
        s.wide = p.on("WIDE");
        s.feedback = p.part("FEEDBACK");
        s.time = p.get("TIME MS") * c.rate / 1000;
    }
    fn chain(in: *[4][2]Pair, out: *[4][2]Pair, gains: *const [4]f32, x: Pair) Pair {
        var v = x;
        for (in, out, gains) |*i, *o, a| {
            const y = both(a * a) * (v + o[1]) - i[1];
            i[1] = i[0];
            i[0] = v;
            o[1] = o[0];
            o[0] = y;
            v = y;
        }
        return v;
    }
    pub fn tick(s: *Shifter, x: Pair, _: Pair, cv: f32) Pair {
        const in = x + d.tanh(s.line.read(s.time - 1)) * both(s.feedback);
        // Two copies a quarter of a cycle apart at every frequency.
        const a = s.held;
        s.held = chain(&s.one, &s.one_out, &first, in);
        const b = chain(&s.two, &s.two_out, &second, in);
        s.phase += (s.hz + cv * 1000) / s.rate;
        s.phase -= @floor(s.phase);
        const angle: f32 = @floatCast(s.phase * std.math.tau);
        const cosine = @cos(angle);
        const sine = @sin(angle);
        const y = if (s.kind == 1) in * both(cosine) else a * both(cosine) + b * Pair{ sine, if (s.wide) -sine else sine };
        s.line.push(y);
        return y;
    }
};
