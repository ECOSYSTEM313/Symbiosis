//! Tall Grass: a chorus that is put together from parts. Two of them stand side by side
//! or behind each other, each built after a machine of the past: what the sound is
//! delayed with, what moves the delay, and how the copies are wired to the two sides.
//! Each of these parts can come from another machine.
//!
//! The chips are the ones of `bucket.zig`, and the coils are worked out as a circuit.
//! Speed, delay and depth of the synthesizer were measured on a Juno-60, see there. How
//! the others are wired is known. Their numbers are set by ear.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const bucket = @import("bucket.zig");
const Jet = @import("jet_stream.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const TallGrass = @This();

pub const Line = enum {
    stages_256,
    stages_512,
    stages_1024,
    stages_4096,
    tape,
    coils,
    clean,
    pub const names = [_][]const u8{ "256 stages", "512 stages", "1024 stages", "4096 stages", "Tape", "Coils", "Clean" };
    /// Samples that the chip holds, or none.
    fn pairs(l: Line) usize {
        return switch (l) {
            .stages_256 => 128,
            .stages_512 => 256,
            .stages_1024 => 512,
            .stages_4096 => 2048,
            else => 0,
        };
    }
    /// The filters around it, by their place in `corners`.
    fn filter(l: Line) usize {
        return switch (l) {
            .stages_512 => 1,
            .stages_4096 => 2,
            else => 0,
        };
    }
    const corners = [_]f32{ 10000, 8000, 6000 };
};
pub const Motion = enum {
    triangle,
    sine,
    twin,
    drift,
    touch,
    pub const names = [_][]const u8{ "Triangle", "Sine", "Twin", "Drift", "Touch" };
};
pub const Wiring = enum {
    single,
    pair,
    crossed,
    three,
    pub const names = [_][]const u8{ "Single", "Pair", "Crossed", "Three" };
    fn voices(w: Wiring) usize {
        return switch (w) {
            .single => 1,
            .pair, .crossed => 2,
            .three => 3,
        };
    }
};
pub const Model = enum {
    big_pedal,
    small_pedal,
    poly_synth,
    wide_rack,
    strings,
    three_rack,
    scanner,
    tape_twin,
    pub const names = [_][]const u8{ "Big pedal", "Small pedal", "Poly synth", "Wide rack", "Strings", "Three rack", "Scanner", "Tape twin" };
    /// Hertz, milliseconds, and how far they swing to both sides.
    const Make = struct { line: Line, motion: Motion, wiring: Wiring, hz: f32, ms: f32, swing: f32 };
    fn make(m: Model) Make {
        return switch (m) {
            .big_pedal => .{ .line = .stages_512, .motion = .triangle, .wiring = .single, .hz = 0.5, .ms = 4.5, .swing = 1.2 },
            .small_pedal => .{ .line = .stages_1024, .motion = .triangle, .wiring = .single, .hz = 0.9, .ms = 5.5, .swing = 1 },
            .poly_synth => .{ .line = .stages_256, .motion = .triangle, .wiring = .pair, .hz = 0.513, .ms = 3.505, .swing = 1.845 },
            .wide_rack => .{ .line = .stages_1024, .motion = .triangle, .wiring = .crossed, .hz = 0.35, .ms = 6, .swing = 0.9 },
            .strings => .{ .line = .stages_256, .motion = .twin, .wiring = .three, .hz = 0.6, .ms = 5, .swing = 1.6 },
            .three_rack => .{ .line = .stages_1024, .motion = .sine, .wiring = .three, .hz = 0.45, .ms = 8, .swing = 1.5 },
            .scanner => .{ .line = .coils, .motion = .triangle, .wiring = .single, .hz = 6.9, .ms = 1, .swing = 0.4 },
            .tape_twin => .{ .line = .tape, .motion = .drift, .wiring = .pair, .hz = 0.4, .ms = 22, .swing = 2 },
        };
    }
};
pub const Routing = enum {
    parallel,
    series,
    sides,
    bands,
    pub const names = [_][]const u8{ "Parallel", "A into B", "Left / right", "Low / high" };
};
/// How fast a chip can pass its samples on, in hertz. One with many stages cannot make
/// a short delay.
const fastest = 200000;
const most_ms = 95;
/// Frames between two looks at the wave.
const pace = 8;
const highest = 6;

fn orOwn(comptime names: []const []const u8) []const []const u8 {
    return &([_][]const u8{"Own"} ++ names[0..names.len].*);
}
fn side(comptime s: []const u8, model: Model) [8]d.Param {
    return .{
        d.choice("MODEL" ++ s, &Model.names, @backingInt(model)),
        d.choice("LINE" ++ s, orOwn(&Line.names), 0),
        d.choice("MOTION" ++ s, orOwn(&Motion.names), 0),
        d.choice("WIRING" ++ s, orOwn(&Wiring.names), 0),
        .{ .name = "SPEED" ++ s, .min = 10, .max = 1000, .initial = 100, .log = true, .digits = 2 },
        d.choice("SYNC" ++ s, &d.sync_names, 0),
        d.knob("DEPTH" ++ s, 50),
        .{ .name = "TIME" ++ s, .min = 25, .max = 400, .initial = 100, .log = true, .digits = 2 },
    };
}
pub const info = Info{
    .name = "Tall Grass",
    .what = "Modular chorus",
    .words = "chorus ensemble vibrato dual modular bbd bucket brigade dimension tri stereo juno solina string machine scanner hammond ce-1 ce-2 pedal tape adt doubler",
    .cv = "Sway",
    .mix = 50,
    .params = &(side(" A", .poly_synth) ++ side(" B", .wide_rack) ++ [_]d.Param{
        d.choice("ROUTING", &Routing.names, 0),
        d.knob("BLEND", 50),
        d.curved("SPLIT HZ", 80, 8000, 400),
        d.range("PHASE B", 0, 360, 90),
        d.range("FEEDBACK", -90, 90, 0),
        d.range("DRIVE DB", -12, 24, 0),
        d.knob("NOISE", 0),
        d.choice("COLOR", &.{ "Clean", "JFET", "Class A", "Triode", "Germanium" }, 0),
        d.curved("LOW CUT", 20, 2000, 40),
        d.curved("TONE HZ", 1000, 20000, 20000),
        d.range("WIDTH", 0, 200, 100),
    }),
};

/// Eighteen coils in a row with a capacitor behind each, as in the vibrato of an organ.
/// The sound takes a little longer to each of them, and a wheel goes to and fro over
/// all of them. All their voltages and currents are solved for at once in each frame.
const Coils = struct {
    const count = 18;
    /// The wire of each has some resistance, as a share of the one at the end. Without
    /// it, tones near the highest one would run to and fro in there for seconds.
    const wire = 0.02;
    volts: [count + 1]Pair = @splat(both(0)),
    amps: [count + 1]Pair = @splat(both(0)),
    /// Half a frame over the time that one of them takes.
    g: f32 = 0,
    /// What is left of a current after the wire.
    left: f32 = 1,
    last: Pair = both(0),
    over: [count + 1]f32 = @splat(0),
    share: [count + 1]f32 = @splat(0),
    fn set(c: *Coils, frames: f32) void {
        const g = 0.5 / frames;
        if (g == c.g) return;
        c.g = g;
        c.left = 1 / (1 + g * wire);
        const both_ways = g * g * c.left;
        // There is a resistor before the first one, too.
        c.over[0] = 1 / (1 + g * c.left);
        c.share[0] = g * c.left * c.over[0];
        for (1..count + 1) |k| {
            // The last one ends in a resistor, so that nothing comes back.
            const middle = if (k == count) 1 + both_ways + g else 1 + 2 * both_ways;
            c.over[k] = 1 / (middle - both_ways * c.share[k - 1]);
            c.share[k] = both_ways * c.over[k];
        }
    }
    fn tick(c: *Coils, x: Pair) void {
        const g = both(c.g);
        // Each value is the sum of the one before and the new one.
        var sum: [count + 1]Pair = undefined;
        sum[0] = (c.last + x - c.amps[1] * both(c.left)) * both(2 * c.over[0]);
        c.last = x;
        for (1..count + 1) |k| {
            const next = if (k == count) both(0) else c.amps[k + 1];
            const right = both(2) * c.volts[k] + both(2 * c.left) * g * (c.amps[k] - next);
            sum[k] = right * both(c.over[k]) + sum[k - 1] * both(c.share[k]);
        }
        var k: usize = count;
        while (k > 0) {
            k -= 1;
            sum[k] += sum[k + 1] * both(c.share[k]);
        }
        for (1..count + 1) |i| c.amps[i] = (both(2) * c.amps[i] + g * (sum[i - 1] - sum[i])) * both(c.left) - c.amps[i];
        for (&c.volts, sum) |*v, twice| v.* = twice - v.*;
    }
    fn read(c: *const Coils, at: f32) Pair {
        const x = std.math.clamp(at, 0, count);
        const i: usize = @intFromFloat(@min(count - 1, x));
        return c.volts[i] + (c.volts[i + 1] - c.volts[i]) * both(x - @as(f32, @floatFromInt(i)));
    }
};

const Chip = bucket.Chip(2048);
/// What an engine is built of. A change is made while it is silent.
const Parts = struct { line: Line = .clean, motion: Motion = .triangle, wiring: Wiring = .single };
const Common = struct { filters: [Line.corners.len]bucket.Filter, drive: f32 = 1, make: f32 = 1, hiss: f32 = 0, feedback: f32 = 0, split: f32 = 0, dull: f32 = 0, clock: f32 = 0, noise: d.Noise = .{} };
const Engine = struct {
    /// Only what `look` has built is run. Until then these stand for nothing.
    is: Parts = .{},
    want: Parts = .{},
    built: bool = false,
    /// From 0 to 1, for the change of parts. What is new stays silent until the sound
    /// has come through it.
    fade: f32 = 0,
    pass: f32 = 0,
    wait: f32 = 0,
    /// How much of it is heard.
    gain: f32 = 0,
    level: f32 = 0,
    chips: [3]Chip = @splat(.{}),
    coils: Coils = .{},
    past: d.Line,
    lfo: d.Lfo = .{},
    quick: d.Lfo = .{},
    ahead: f32 = 0,
    /// As the knobs have them, and as they are.
    goal: [3]f32 = @splat(0),
    now: [3]f32 = @splat(0),
    fresh: bool = true,
    env: f32 = 0,
    reach: f32 = 0,
    /// Where each voice is read, and its change with each frame. For chips it is their
    /// speed, for coils the place among them, and else a distance in frames.
    at: [3]f32 = @splat(0),
    step: [3]f32 = @splat(0),
    back: Pair = both(0),
    bass: Pair = both(0),
    dull: Pair = both(0),

    fn silent(e: *const Engine) bool {
        return e.level == 0 and e.gain == 0;
    }
    fn clear(e: *Engine) void {
        for (&e.chips) |*c| c.* = .{ .pairs = @max(1, e.is.line.pairs()) };
        e.coils = .{};
        @memset(e.past.data, both(0));
        e.back = both(0);
        e.bass = both(0);
        e.dull = both(0);
        e.fresh = true;
    }
    fn look(e: *Engine, cv: f32, rate: f32) void {
        // About 5 ms for the way out, and the same back in.
        if (!e.built or (e.fade == 0 and !std.meta.eql(e.is, e.want))) {
            e.is = e.want;
            e.built = true;
            e.clear();
        }
        e.wait = @max(0, e.wait - pace);
        e.pass = @as(f32, if (!std.meta.eql(e.is, e.want)) -1 else if (e.wait > 0) 0 else 1) / (0.005 * rate);
        const slow = d.reach(30, rate / pace);
        for (&e.now, e.goal) |*v, to| v.* = if (e.fresh) to else v.* + (to - v.*) * slow;
        const ms, const swing, const depth = e.now;
        if (e.is.line == .coils) e.coils.set(@max(0.05, ms) * 0.05 * 0.001 * rate);
        const n = e.is.wiring.voices();
        for (0..n) |k| {
            const later = @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(n));
            const at = e.ahead + later;
            const wave = cv + switch (e.is.motion) {
                .triangle => e.lfo.at(1, at),
                .sine => e.lfo.at(0, at),
                // A slow sway with a quick shiver on top.
                .twin => e.lfo.at(1, at) + 0.125 * e.quick.at(1, at),
                .drift => e.lfo.at(6, at),
                // The louder it is, the farther. The voices go different ways.
                .touch => @min(1, 2 * e.env) * @cos(std.math.tau * at),
            };
            const to = if (e.is.line == .coils)
                // The deeper it is, the more of the coils the wheel goes over.
                Coils.count * depth * (0.5 + 0.5 * std.math.clamp(wave, -1, 1))
            else blk: {
                const far = std.math.clamp(ms + @min(2 * depth * swing, 0.9 * ms) * std.math.clamp(wave, -1.2, 1.2), 0.3, most_ms) * 0.001 * rate;
                const pairs: f32 = @floatFromInt(e.is.line.pairs());
                break :blk if (pairs > 0) @min(pairs / far, fastest / rate) else far;
            };
            if (e.fresh) {
                e.at[k] = to;
                // The farthest that any chip gets, and what filters and coils take.
                const pairs: f32 = @floatFromInt(e.is.line.pairs());
                e.wait = @max(2 * (ms + 2 * swing) * 0.001 * rate, if (pairs > 0) 1.5 * pairs / to else 0) + 0.002 * rate;
            }
            e.step[k] = (to - e.at[k]) * (1.0 / @as(f32, pace));
        }
        e.fresh = false;
    }
    fn tick(e: *Engine, in: Pair, c: *Common) Pair {
        // One that woke in the middle of a block is built at the next look, up to 7 frames
        // later. Until then there is nothing to run.
        if (!e.built) return both(0);
        e.lfo.next();
        e.quick.next();
        e.env += (d.loudest(in) - e.env) * e.reach;
        const x = in + d.tanh(e.back) * both(c.feedback);
        const middle = (x[0] + x[1]) * 0.5;
        const single = e.is.wiring == .single;
        const each = [3]f32{ if (single) middle else x[0], x[1], middle };
        const n = e.is.wiring.voices();
        for (e.at[0..n], e.step[0..n]) |*v, by| v.* += by;
        var y: [3]f32 = @splat(0);
        switch (e.is.line) {
            .stages_256, .stages_512, .stages_1024, .stages_4096 => {
                const filter = &c.filters[e.is.line.filter()];
                for (y[0..n], e.chips[0..n], each[0..n], e.at[0..n]) |*to, *chip, sound, speed| to.* = chip.tick(filter, sound, speed, c.drive, c.make, c.hiss, &c.noise);
            },
            .tape, .coils, .clean => {
                const tape = e.is.line == .tape;
                var sound: Pair = if (single) both(middle) else x;
                if (tape) sound = d.tanh(sound * both(c.drive)) * both(c.make) + c.noise.pair() * both(c.hiss);
                if (e.is.line == .coils) e.coils.tick(sound) else e.past.push(sound);
                for (y[0..n], e.at[0..n], 0..) |*to, at, k| {
                    const v = if (e.is.line == .coils) e.coils.read(at) else e.past.smooth(at);
                    to.* = if (k == 2) (v[0] + v[1]) * 0.5 else @as([2]f32, v)[k];
                }
            },
        }
        // What goes round must not grow, however much is driven or added up.
        const own = both(1 / @max(1, c.drive * c.make));
        var out: Pair = switch (e.is.wiring) {
            .single => both(y[0]),
            .pair, .crossed => .{ y[0], y[1] },
            .three => .{ y[0], y[1] },
        };
        if (e.is.line == .coils) {
            // Coils ring near the highest tone that they let through, so that one stays out.
            e.dull += (out - e.dull) * both(c.dull);
            e.back = e.dull * both(0.8);
        } else if (e.is.line.pairs() > 0) {
            // A slow clock lets the filters overshoot from one sample into the next.
            e.back = out * own * both(@min(1, 0.85 + e.at[0] * c.clock));
        } else e.back = out * own;
        switch (e.is.wiring) {
            .single, .pair => {},
            .crossed => {
                // Each side also has the other one upside down, but for its bass.
                const other = d.swap(out);
                e.bass += (other - e.bass) * both(c.split);
                out = (out - (other - e.bass) * both(0.6)) * both(0.9);
            },
            .three => out = (out + both(0.7 * y[2])) * both(0.82),
        }
        e.fade = std.math.clamp(e.fade + e.pass, 0, 1);
        return out * both(e.fade);
    }
};

a: Engine,
b: Engine,
common: Common,
routing: Routing = .parallel,
rate: f32,
count: usize = 0,
follow: f32 = 0,
cut: d.Svf = .{},
cut_setup: d.Svf.Setup = .{},
bands: [2]d.Svf = @splat(.{}),
band_setup: [2]d.Svf.Setup = @splat(.{}),
top: d.Svf = .{},
top_setup: d.Svf.Setup = .{},
open: bool = true,
width: f32 = 1,
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
color: Jet.Color = .clean,
even: Pair = both(0),
settle: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !TallGrass {
    const room = rate * (most_ms + 1) * 0.001;
    var a = try d.Line.init(alloc, room);
    errdefer a.deinit(alloc);
    const b = try d.Line.init(alloc, room);
    const curves = studio.curves();
    var common = Common{ .filters = undefined };
    for (&common.filters, Line.corners) |*f, hz| f.* = .init(hz, rate);
    return .{ .a = .{ .past = a }, .b = .{ .past = b }, .common = common, .rate = rate, .curves = curves, .stage = .{ .curve = &curves[0] } };
}
pub fn deinit(s: *TallGrass, alloc: std.mem.Allocator) void {
    s.a.past.deinit(alloc);
    s.b.past.deinit(alloc);
}
fn part(comptime E: type, picked: usize, own: E) E {
    return if (picked == 0) own else @fromBackingInt(@intCast(picked - 1));
}
pub fn begin(s: *TallGrass, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.routing = @fromBackingInt(@intCast(p.pick("ROUTING")));
    inline for (.{ &s.a, &s.b }, .{ " A", " B" }) |e, which| {
        const model: Model = @fromBackingInt(@intCast(p.pick("MODEL" ++ which)));
        const make = model.make();
        e.want = .{ .line = part(Line, p.pick("LINE" ++ which), make.line), .motion = part(Motion, p.pick("MOTION" ++ which), make.motion), .wiring = part(Wiring, p.pick("WIRING" ++ which), make.wiring) };
        const hz = make.hz * p.get("SPEED" ++ which);
        e.lfo.begin(c, hz, p.pick("SYNC" ++ which));
        e.quick.begin(c, @min(12, @as(f32, @floatCast(e.lfo.step)) * c.rate * 10), 0);
        e.reach = d.reach(25 / hz, c.rate);
        const time = p.get("TIME" ++ which);
        // The coils are as long as a chip is late, whatever machine they come from.
        e.goal = .{ if (e.want.line == .coils) time else make.ms * time, make.swing, p.part("DEPTH" ++ which) };
    }
    s.b.ahead = p.get("PHASE B") / 360;
    const blend = p.part("BLEND");
    var ga = @min(1, 2 - 2 * blend);
    var gb = @min(1, 2 * blend);
    if (s.routing == .parallel or s.routing == .series) {
        const all = @sqrt(ga * ga + gb * gb);
        ga /= all;
        gb /= all;
    }
    s.a.level = ga;
    s.b.level = gb;
    s.follow = d.reach(20, c.rate);
    s.common.drive = 0.2 * p.gain("DRIVE DB");
    s.common.make = 0.35 / d.tanh(0.35 * s.common.drive);
    s.common.hiss = p.part("NOISE") * 0.02;
    s.common.feedback = p.part("FEEDBACK");
    s.common.split = d.corner(250, c.rate);
    s.common.dull = d.corner(1500, c.rate);
    s.common.clock = 0.15 * c.rate / 20000;
    s.cut_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    const middle = p.get("SPLIT HZ");
    s.band_setup = .{ .init(.low, middle, std.math.sqrt1_2, 0, c.rate), .init(.high, middle, std.math.sqrt1_2, 0, c.rate) };
    s.open = d.open(p.get("TONE HZ"));
    s.top_setup = .init(.low, p.get("TONE HZ"), std.math.sqrt1_2, 0, c.rate);
    s.width = p.part("WIDTH");
    s.settle = d.corner(8, c.rate);
    const color: Jet.Color = @fromBackingInt(@intCast(p.pick("COLOR")));
    if (color == s.color) return;
    s.color = color;
    if (color.circuit()) |k| {
        s.stage = .{ .curve = &s.curves[@backingInt(k)] };
        s.stage.set(k, 0, c.rate);
    }
}
pub fn tick(s: *TallGrass, in: Pair, _: Pair, cv: f32) Pair {
    if (s.count == 0) inline for (.{ &s.a, &s.b }) |e| {
        e.gain += (e.level - e.gain) * @min(1, s.follow * pace);
        if (@abs(e.level - e.gain) < 0.0001) e.gain = e.level;
        // One that nobody hears rests, and starts afresh.
        if (e.silent()) {
            e.built = false;
            e.fade = 0;
        } else e.look(cv, s.rate);
    };
    s.count = (s.count + 1) % pace;
    var x = s.cut.tick(&s.cut_setup, in);
    if (s.color != .clean) {
        x = s.stage.tick(x * both(1.5)) * both(1.0 / 1.5);
        s.even += (x - s.even) * both(s.settle);
        x -= s.even;
    }
    const ga = both(s.a.gain);
    const gb = both(s.b.gain);
    var xa = x;
    var xb = x;
    if (s.routing == .sides) {
        xa = both(x[0]);
        xb = both(x[1]);
    } else if (s.routing == .bands) {
        xa = s.bands[0].tick(&s.band_setup[0], x);
        xb = s.bands[1].tick(&s.band_setup[1], x);
    }
    const ya = if (s.a.silent()) both(0) else s.a.tick(xa, &s.common) * ga;
    // The second one gets what somebody would hear behind the first, sound and copy.
    if (s.routing == .series) xb = (x + ya) / @sqrt(both(1) + ga * ga);
    const yb = if (s.b.silent()) both(0) else s.b.tick(xb, &s.common) * gb;
    var y = switch (s.routing) {
        .parallel, .series, .bands => ya + yb,
        .sides => Pair{ ya[0], yb[1] },
    };
    if (!s.open) y = s.top.tick(&s.top_setup, y);
    y = d.widen(y, s.width);
    return d.limit(y, highest);
}
