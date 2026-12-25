//! What a master is finished with. Kingfisher makes the starts and the tails of sounds
//! stronger or weaker, in nine bands by themselves. Timberline clips, and keeps as
//! much of the detail on top of the bass as there is room for. Bedrock looks after
//! the lowest octaves.
const std = @import("std");
const d = @import("dsp.zig");
const bands = @import("bands.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;

pub const Kingfisher = struct {
    const Nine = bands.Bank(&.{ 60, 120, 250, 500, 1000, 2000, 5000, 10000 });
    const Band = struct {
        /// The last peak, falling, and two followers of it, a quick and a slow one.
        hold: f32 = 0,
        fast: f32 = 0,
        slow: f32 = 0,
        gain: f32 = 1,
        fall: f32 = 0,
        quick: f32 = 0,
        long: f32 = 0,
        glide: f32 = 0,
    };
    bank: Nine = .{},
    band: [Nine.count]Band = @splat(.{}),
    known: [2]f32 = @splat(std.math.nan(f32)),
    attack: f32 = 0,
    sustain: f32 = 0,
    amount: [3]f32 = @splat(1),
    delta: bool = false,
    out: f32 = 1,

    pub const info = d.Info{ .name = "Kingfisher", .what = "Microdynamics", .words = "transient sustain punch impact shaper multiband mastering spiff", .mix = 100, .params = &.{
        d.tenths("ATTACK", -120, 120, 30), d.tenths("SUSTAIN", -120, 120, 0),
        d.range("BASS", 0, 200, 100),      d.range("MID", 0, 200, 100),
        d.range("HIGH", 0, 200, 100),      d.curved("TIME", 25, 400, 100),
        d.toggle("DELTA", false),          d.tenths("OUT DB", -240, 120, 0),
    } };
    pub fn begin(s: *Kingfisher, p: Reader(info.params), c: *const Clock) void {
        s.attack = p.get("ATTACK");
        s.sustain = p.get("SUSTAIN");
        s.amount = .{ p.part("BASS"), p.part("MID"), p.part("HIGH") };
        s.delta = p.on("DELTA");
        s.out = p.gain("OUT DB");
        const time = p.part("TIME");
        if (c.rate == s.known[0] and time == s.known[1]) return;
        s.known = .{ c.rate, time };
        s.bank.set(c.rate);
        for (&s.band, 0..) |*b, k| {
            // A low tone needs longer to say how loud it is.
            const period = 1000 / Nine.middle(k);
            const quick = @max(1.5, period) * time;
            b.fall = 1 - d.reach(@max(5, 3 * period) * time, c.rate);
            b.quick = d.reach(quick, c.rate);
            b.long = d.reach(@max(30, quick * 20), c.rate);
            b.glide = d.reach(@max(0.7, period * 0.2), c.rate);
        }
    }
    pub fn tick(s: *Kingfisher, x: Pair, _: Pair, _: f32) Pair {
        const parts = s.bank.split(x);
        var change = both(0);
        for (&s.band, parts, 0..) |*b, y, k| {
            const now = d.loudest(y);
            b.hold = @max(now, b.hold * b.fall);
            b.fast += (b.hold - b.fast) * b.quick;
            b.slow += (b.hold - b.slow) * b.long;
            // From -1, falling, to 1, rising. It does not ask how loud.
            var t = (b.fast - b.slow) / (b.fast + b.slow + 1e-4);
            // A steady tone ripples a little, which is neither.
            t = if (t > 0.08) (t - 0.08) / 0.92 else if (t < -0.08) (t + 0.08) / 0.92 else 0;
            // A sound that dies away never makes the two followers as unlike as
            // one that begins, so half of that counts for all of it.
            t = std.math.clamp(t * 2, -1, 1);
            const db = (if (t > 0) s.attack * t else -s.sustain * t) * s.amount[k / 3];
            b.gain += (d.linear(db) - b.gain) * b.glide;
            change += y * both(b.gain - 1);
        }
        return (if (s.delta) change else x + change) * both(s.out);
    }
};

pub const Timberline = struct {
    twice: d.Twice = .{},
    past: d.Line,
    low: Pair = both(0),
    share: f32 = 0,
    drive: f32 = 1,
    ceiling: f32 = 1,
    /// Below this, nothing is touched.
    knee: f32 = 1,
    keep: f32 = 0,
    delta: bool = false,

    pub const info = d.Info{ .name = "Timberline", .what = "Clipper", .words = "clip clipper loudness peak soft hard mastering kclip", .mix = 100, .params = &.{
        d.tenths("DRIVE DB", 0, 240, 0),    d.tenths("CEILING", -240, 0, -3),
        d.knob("SOFT", 30),                 d.knob("KEEP", 60),
        d.curved("FROM HZ", 40, 2000, 200), d.toggle("DELTA", false),
    } };
    pub fn init(alloc: std.mem.Allocator, _: f32) !Timberline {
        return .{ .past = try .init(alloc, d.Twice.delay + 1) };
    }
    pub fn deinit(s: *Timberline, alloc: std.mem.Allocator) void {
        s.past.deinit(alloc);
    }
    pub fn begin(s: *Timberline, p: Reader(info.params), c: *const Clock) void {
        s.drive = p.gain("DRIVE DB");
        s.ceiling = p.gain("CEILING");
        s.knee = s.ceiling * (1 - 0.6 * p.part("SOFT"));
        s.keep = p.part("KEEP");
        s.share = d.corner(p.get("FROM HZ"), 2 * c.rate);
        s.delta = p.on("DELTA");
    }
    /// Untouched up to the knee, and never over the ceiling.
    fn bent(s: *const Timberline, x: Pair) Pair {
        const room = s.ceiling - s.knee;
        if (room < 1e-6) return d.limit(x, s.ceiling);
        const a = @abs(x);
        const over = @max(both(0), a - both(s.knee));
        const y = @min(a, both(s.knee) + both(room) * d.tanh(over * both(1 / room)));
        return @select(f32, x < both(0), -y, y);
    }
    /// At twice the rate. The bass is clipped first, and what is on top of it then
    /// only loses what still goes over.
    fn cut(s: *Timberline, x: Pair) Pair {
        s.low += (x - s.low) * both(s.share);
        const whole = s.bent(x);
        const spared = s.bent(s.bent(s.low) + (x - s.low));
        return whole + (spared - whole) * both(s.keep);
    }
    pub fn tick(s: *Timberline, x: Pair, _: Pair, _: f32) Pair {
        s.past.push(x);
        // The filter that brings the rate down again can ring over it a little.
        const y = d.limit(s.twice.run(x * both(s.drive), s, cut), s.ceiling);
        return if (s.delta) s.past.tap(d.Twice.delay) * both(s.drive) - y else y;
    }
    pub fn dry(s: *const Timberline, _: Pair) Pair {
        return s.past.tap(d.Twice.delay);
    }
    pub fn behind(_: Reader(info.params), _: f32) u32 {
        return d.Twice.delay;
    }
};

pub const Bedrock = struct {
    const stages = [_]usize{ 0, 2, 4, 6 };
    cut: [2]d.Svf = @splat(.{}),
    cut_setup: [2]d.Svf.Setup = @splat(.{}),
    side: [2]d.Svf = @splat(.{}),
    side_setup: d.Svf.Setup = .{},
    /// Turns the middle as far as the high pass turns the sides, so that left and
    /// right stay as far apart as they were.
    middle: d.Svf = .{},
    middle_setup: d.Svf.Setup = .{},
    low: [2]d.Svf = @splat(.{}),
    low_setup: d.Svf.Setup = .{},
    above: d.Svf = .{},
    above_setup: d.Svf.Setup = .{},
    below: d.Svf = .{},
    below_setup: d.Svf.Setup = .{},
    under: [2]d.Svf = @splat(.{}),
    under_setup: d.Svf.Setup = .{},
    turned: [6]f32 = @splat(0),
    turned_right: [6]f32 = @splat(0),
    turn: f32 = 0,
    env: f32 = 0,
    fall: f32 = 0,
    rise: f32 = 0,
    /// The octave below: it changes over with every second time the bass goes up.
    flip: f32 = 1,
    was: bool = false,
    cutting: bool = false,
    narrow: bool = false,
    over: f32 = 0,
    sub: f32 = 0,
    rotate: usize = 0,
    out: f32 = 1,

    pub const info = d.Info{ .name = "Bedrock", .what = "Bass management", .words = "low end mono subsonic harmonics subharmonic missing fundamental octave sub phase rotator mastering", .params = &.{
        d.range("CUT HZ", 0, 60, 0),       d.range("MONO HZ", 0, 400, 120),
        d.knob("HARMONIC", 0),             d.knob("SUB", 0),
        d.curved("FROM HZ", 40, 200, 100), d.choice("ROTATE", &.{ "Off", "2", "4", "6" }, 0),
        d.tenths("OUT DB", -240, 120, 0),
    } };
    pub fn begin(s: *Bedrock, p: Reader(info.params), c: *const Clock) void {
        const rate = c.rate;
        const cut = p.get("CUT HZ");
        s.cutting = cut > 0;
        s.cut_setup = .{ .init(.high, @max(5, cut), 0.541, 0, rate), .init(.high, @max(5, cut), 1.307, 0, rate) };
        const mono = p.get("MONO HZ");
        s.narrow = mono > 0;
        s.side_setup = .init(.high, @max(5, mono), 0.707, 0, rate);
        s.middle_setup = .init(.all, @max(5, mono), 0.707, 0, rate);
        const from = p.get("FROM HZ");
        s.low_setup = .init(.low, from, 0.707, 0, rate);
        // What is made of a tone lies above it, and not far above.
        s.above_setup = .init(.high, from * 0.75, 0.707, 0, rate);
        s.below_setup = .init(.low, from * 5, 0.707, 0, rate);
        s.under_setup = .init(.low, from * 0.6, 0.707, 0, rate);
        s.over = p.part("HARMONIC");
        s.sub = p.part("SUB");
        s.rotate = stages[p.pick("ROTATE")];
        const t = @tan(std.math.pi * 120 / rate);
        s.turn = (t - 1) / (t + 1);
        s.rise = d.reach(1, rate);
        s.fall = d.reach(80, rate);
        s.out = p.gain("OUT DB");
    }
    fn rotated(s: *Bedrock, v: f32, state: *[6]f32) f32 {
        var x = v;
        for (state[0..s.rotate]) |*z| {
            const y = s.turn * x + z.*;
            z.* = x - s.turn * y;
            x = y;
        }
        return x;
    }
    pub fn tick(s: *Bedrock, x: Pair, _: Pair, _: f32) Pair {
        var y = x;
        if (s.cutting) for (&s.cut, &s.cut_setup) |*f, *setup| {
            y = f.tick(setup, y);
        };
        if (s.narrow) {
            const mid = s.middle.tick(&s.middle_setup, both((y[0] + y[1]) * 0.5))[0];
            var side = both((y[0] - y[1]) * 0.5);
            for (&s.side) |*f| side = f.tick(&s.side_setup, side);
            y = .{ mid + side[0], mid - side[0] };
        }
        if (s.over > 0 or s.sub > 0) {
            var bass = both((y[0] + y[1]) * 0.5);
            for (&s.low) |*f| bass = f.tick(&s.low_setup, bass);
            const b = bass[0];
            const now = @abs(b);
            s.env += (now - s.env) * if (now > s.env) s.rise else s.fall;
            // As a wave that just reaches 1, of which each overtone can be made.
            const u = std.math.clamp(b / @max(1e-6, s.env), -1, 1);
            const sq = u * u;
            const made = 0.6 * (2 * sq - 1) + 0.3 * (4 * sq * u - 3 * u) + 0.1 * (8 * sq * sq - 8 * sq + 1);
            const harmonics = s.below.tick(&s.below_setup, s.above.tick(&s.above_setup, both(made * s.env)));
            y += harmonics * both(s.over);
            if (b > s.env * 0.1 and !s.was) {
                s.was = true;
                s.flip = -s.flip;
            } else if (b < -s.env * 0.1) s.was = false;
            var octave = both(s.flip * s.env);
            for (&s.under) |*f| octave = f.tick(&s.under_setup, octave);
            y += octave * both(s.sub);
        }
        if (s.rotate > 0) y = .{ s.rotated(y[0], &s.turned), s.rotated(y[1], &s.turned_right) };
        return y * both(s.out);
    }
};
