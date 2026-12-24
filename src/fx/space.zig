//! Echo, reverb and beat repeat.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;

pub const Echo = struct {
    line: d.Line,
    kind: usize = 0,
    target: Pair = both(1),
    time: Pair = both(-1),
    glide: f32 = 1,
    feedback: f32 = 0,
    low: d.Svf = .{},
    high: d.Svf = .{},
    low_setup: d.Svf.Setup = .{},
    high_setup: d.Svf.Setup = .{},
    phase: f32 = 0,
    step: f32 = 0,
    depth: f32 = 0,
    wobble: f32 = 0,
    noise: d.Noise = .{},
    drift: [2]f32 = @splat(0),
    slow: f32 = 0,
    drive: f32 = 1,
    duck: f32 = 0,
    env: f32 = 0,
    rates: [2]f32 = @splat(1),
    width: f32 = 1,
    pub const info = Info{ .name = "Lost Valley", .what = "Echo", .words = "delay ping pong tape", .cv = "Time", .mix = 30, .params = &.{
        d.choice("MODE", &.{ "Stereo", "Ping pong" }, 0), d.choice("SYNC", &d.sync_names, 8), d.curved("TIME MS", 1, 4000, 375),
        d.range("SPREAD", -50, 50, 0),                    d.range("FEEDBACK", 0, 120, 45),    d.curved("LOW CUT", 20, 5000, 120),
        d.curved("HIGH CUT", 200, 20000, 6000),           d.knob("DRIVE", 15),                d.Param{ .name = "MOD HZ", .min = 1, .max = 2000, .initial = 50, .log = true, .digits = 2 },
        d.knob("MOD", 8),                                 d.knob("WOBBLE", 0),                d.knob("DUCK", 0),
        d.range("WIDTH", 0, 200, 100),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Echo {
        return .{ .line = try .init(alloc, rate * 5) };
    }
    pub fn deinit(s: *Echo, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
    }
    pub fn begin(s: *Echo, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("MODE");
        const sync = p.pick("SYNC");
        const seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
        const spread = p.part("SPREAD");
        // What is too long for the memory is halved until it fits.
        var frames = seconds * c.rate;
        const top = s.line.most() / 1.6;
        while (frames > top) frames /= 2;
        s.target = both(frames) * Pair{ 1 - @min(0, spread), 1 + @max(0, spread) };
        if (s.time[0] < 0) s.time = s.target;
        s.glide = d.reach(70, c.rate);
        s.feedback = p.part("FEEDBACK");
        s.low_setup = .init(.high, p.get("LOW CUT"), 0.6, 0, c.rate);
        s.high_setup = if (d.open(p.get("HIGH CUT"))) .{} else .init(.low, p.get("HIGH CUT"), 0.6, 0, c.rate);
        s.step = p.get("MOD HZ") / c.rate;
        const depth = p.part("MOD");
        s.depth = depth * depth * 0.006 * c.rate;
        s.wobble = p.part("WOBBLE") * 0.012 * c.rate;
        s.slow = d.corner(1.5, c.rate);
        s.drive = 1 + 5 * p.part("DRIVE");
        s.duck = p.part("DUCK");
        s.rates = .{ d.reach(4, c.rate), d.reach(180, c.rate) };
        s.width = p.part("WIDTH");
    }
    pub fn tick(s: *Echo, x: Pair, _: Pair, cv: f32) Pair {
        const bend = if (cv == 0) 1 else @exp2(cv * 2);
        s.time += (s.target * both(bend) - s.time) * both(s.glide);
        s.phase += s.step;
        s.phase -= @floor(s.phase);
        var move = both(0);
        if (s.depth > 0) move += Pair{ @sin(std.math.tau * s.phase), @cos(std.math.tau * s.phase) } * both(s.depth);
        if (s.wobble > 0) {
            // Slow noise, as from a worn tape.
            s.drift[0] += (s.noise.next() - s.drift[0]) * s.slow;
            s.drift[1] += (s.drift[0] - s.drift[1]) * s.slow;
            move += both(std.math.clamp(s.drift[1] / @sqrt(s.slow) * 1.6, -1, 1) * s.wobble);
        }
        const y = s.line.apart(@max(both(1), s.time - both(1) + move));
        const drive = both(s.drive);
        // At low levels nothing changes, and past full level it holds.
        const back = d.tanh(s.high.tick(&s.high_setup, s.low.tick(&s.low_setup, y)) * drive) / drive;
        const mono = (x[0] + x[1]) * 0.5;
        s.line.push(if (s.kind == 1) Pair{ mono, 0 } + d.swap(back) * both(s.feedback) else x + back * both(s.feedback));
        const level = @min(1, d.loudest(x));
        s.env += (level - s.env) * s.rates[if (level > s.env) 0 else 1];
        return d.widen(y, s.width) * both(1 / (1 + s.duck * s.env * 12));
    }
};

const Eight = @Vector(8, f32);
/// Eight delays that feed each other, after four that blur the start.
pub const Reverb = struct {
    before: d.Line,
    blur: [4]d.Line,
    tank: []Eight,
    head: usize = 0,
    damped: Eight = @splat(0),
    phase: f32 = 0,
    step: f32 = 0,
    reach: f32 = 0,
    size: f32 = 0,
    goal: f32 = 1,
    glide: f32 = 1,
    gains: Eight = @splat(0),
    damp: f32 = 1,
    frozen: bool = false,
    level: f32 = 1,
    late: f32 = 0,
    early: f32 = 0,

    soft: f32 = 0,
    width: f32 = 1,
    low: d.Svf = .{},
    high: d.Svf = .{},
    low_setup: d.Svf.Setup = .{},
    high_setup: d.Svf.Setup = .{},
    rate: f32 = 48000,
    open: f32 = 1,
    /// Milliseconds at size 1. No two share a rhythm.
    const lengths = Eight{ 29.7, 37.1, 41.1, 43.7, 53.3, 59.9, 67.7, 73.1 };
    const blurs = [4]f32{ 4.77, 3.6, 12.73, 9.31 };
    pub const info = Info{ .name = "Sunken Temple", .what = "Reverb", .words = "room hall freeze", .mix = 30, .params = &.{
        d.curved("DECAY MS", 100, 60000, 2200), d.knob("SIZE", 60),                     d.range("PRE MS", 0, 250, 12),
        d.curved("LOW CUT", 20, 2000, 150),     d.curved("HIGH CUT", 500, 20000, 9000), d.curved("DAMP HZ", 500, 20000, 5500),
        d.knob("DIFFUSE", 80),                  d.knob("EARLY", 40),                    d.knob("MOD", 25),
        d.range("WIDTH", 0, 200, 100),          d.toggle("FREEZE", false),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Reverb {
        var before = try d.Line.init(alloc, rate * 0.36);
        errdefer before.deinit(alloc);
        var blur: [4]d.Line = undefined;
        var made: usize = 0;
        errdefer for (blur[0..made]) |*l| l.deinit(alloc);
        for (&blur, blurs) |*l, ms| {
            l.* = try .init(alloc, ms * rate / 1000 + 2);
            made += 1;
        }
        const tank = try alloc.alloc(Eight, try std.math.ceilPowerOfTwo(usize, @intFromFloat(rate * 0.19)));
        @memset(tank, @splat(0));
        return .{ .before = before, .blur = blur, .tank = tank };
    }
    pub fn deinit(s: *Reverb, alloc: std.mem.Allocator) void {
        s.before.deinit(alloc);
        for (&s.blur) |*l| l.deinit(alloc);
        alloc.free(s.tank);
    }
    pub fn begin(s: *Reverb, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        s.goal = 0.2 * std.math.pow(f32, 12, p.part("SIZE"));
        if (s.size == 0) s.size = s.goal;
        s.glide = d.reach(200, c.rate);
        s.frozen = p.on("FREEZE");
        const decay = p.get("DECAY MS");
        if (s.frozen) s.gains = @splat(1) else {
            s.gains = @exp(lengths * @as(Eight, @splat(s.goal * -6.9078 / decay)));
            const g = @reduce(.Add, s.gains) / 8;
            // Long tails pile up, so they enter more quietly.
            s.level = std.math.pow(f32, 1 - g * g, 0.4);
        }
        s.damp = if (s.frozen or d.open(p.get("DAMP HZ"))) 1 else d.corner(p.get("DAMP HZ"), c.rate);
        s.step = 0.55 / c.rate;
        s.reach = if (s.frozen) 0 else p.part("MOD") * 0.0007 * c.rate;
        s.late = p.get("PRE MS") * c.rate / 1000;
        s.early = p.part("EARLY");
        s.soft = p.part("DIFFUSE") * 0.72;
        s.width = p.part("WIDTH");
        s.low_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
        s.high_setup = if (d.open(p.get("HIGH CUT"))) .{} else .init(.low, p.get("HIGH CUT"), std.math.sqrt1_2, 0, c.rate);
    }
    fn mixed(v: Eight) Eight {
        // A Hadamard matrix: every delay feeds all of them with the same energy.
        const a = @shuffle(f32, v, undefined, [8]i32{ 1, 0, 3, 2, 5, 4, 7, 6 });
        const one = a + v * Eight{ 1, -1, 1, -1, 1, -1, 1, -1 };
        const b = @shuffle(f32, one, undefined, [8]i32{ 2, 3, 0, 1, 6, 7, 4, 5 });
        const two = b + one * Eight{ 1, 1, -1, -1, 1, 1, -1, -1 };
        const e = @shuffle(f32, two, undefined, [8]i32{ 4, 5, 6, 7, 0, 1, 2, 3 });
        return (e + two * Eight{ 1, 1, 1, 1, -1, -1, -1, -1 }) * @as(Eight, @splat(0.35355339));
    }
    pub fn tick(s: *Reverb, in: Pair, _: Pair, _: f32) Pair {
        s.open += ((if (s.frozen) @as(f32, 0) else 1) - s.open) * 0.002;
        s.size += (s.goal - s.size) * s.glide;
        if (@abs(s.goal - s.size) < 0.00001) s.size = s.goal;
        s.before.push(s.high.tick(&s.high_setup, s.low.tick(&s.low_setup, in)));
        var x = s.before.read(s.late);
        // The first walls, between the sound itself and the tail.
        var early = both(0);
        const walls = [_]struct { f32, f32, f32 }{ .{ 7.1, 0.75, 0.3 }, .{ 11.3, 0.25, 0.7 }, .{ 17.9, 0.55, 0.2 }, .{ 23.3, 0.2, 0.5 }, .{ 31.7, 0.35, 0.15 }, .{ 40.1, 0.1, 0.3 } };
        if (s.early > 0) for (walls) |w| {
            early += s.before.read(s.late + w[0] * s.size * s.rate / 1000) * Pair{ w[1], w[2] };
        };
        for (&s.blur, blurs) |*l, ms| {
            const old = l.tap(@as(usize, @intFromFloat(ms * s.rate / 1000)) - 1);
            const new = x - old * both(s.soft);
            l.push(new);
            x = old + new * both(s.soft);
        }
        s.phase += s.step;
        s.phase -= @floor(s.phase);
        var far = lengths * @as(Eight, @splat(s.size * s.rate / 1000));
        if (s.reach > 0) {
            const angle = (Eight{ 0, 0.37, 0.71, 0.13, 0.53, 0.89, 0.27, 0.61 } + @as(Eight, @splat(s.phase))) * @as(Eight, @splat(std.math.tau));
            far += @sin(angle) * @as(Eight, @splat(s.reach));
        }
        // Between two frames some treble gets lost, which a frozen tail would
        // not survive.
        if (s.frozen) far = @round(far);
        var out: Eight = undefined;
        const mask = s.tank.len - 1;
        inline for (0..8) |i| {
            const at = std.math.clamp(far[i], 2, @as(f32, @floatFromInt(mask - 3)));
            const whole: usize = @intFromFloat(at);
            const t = at - @floor(at);
            const a = s.tank[(s.head -% whole +% 1) & mask][i];
            const b = s.tank[(s.head -% whole) & mask][i];
            const c = s.tank[(s.head -% whole -% 1) & mask][i];
            const e = s.tank[(s.head -% whole -% 2) & mask][i];
            const c1 = (c - a) * 0.5;
            const c2 = a - b * 2.5 + c * 2 - e * 0.5;
            const c3 = (e - a) * 0.5 + (b - c) * 1.5;
            out[i] = ((c3 * t + c2) * t + c1) * t + b;
        }
        s.damped += (out - s.damped) * @as(Eight, @splat(s.damp));
        if (s.frozen) s.damped = out;
        x *= both(s.open * s.level * 0.5);
        const feed = Eight{ x[0], x[1], x[0], x[1], -x[0], x[1], x[0], -x[1] };
        s.tank[s.head] = mixed(s.damped * s.gains) + feed;
        s.head = (s.head + 1) & mask;
        const tail = Pair{ out[0] + out[2] - out[4] + out[6], out[1] - out[3] + out[5] + out[7] };
        return d.widen(tail + early * both(s.early), s.width);
    }
};

/// Catches a slice of what plays and repeats it.
pub const BeatRepeat = struct {
    line: d.Line,
    /// Frames since the repeat began, while there is one.
    now: ?usize = null,
    slice: usize = 1000,
    length: usize = 0,

    grid: usize = 0,
    vary: f32 = 0,
    chance: f32 = 1,
    interval: f64 = 4,
    offset: f64 = 0,
    gate: f64 = 1,
    beats: f64 = 0,
    step: f64 = 0,
    last: i64 = 0,
    fresh: bool = true,
    speed: f32 = 1,
    sink: f32 = 0,
    decay: f32 = 1,
    level: f32 = 1,
    kind: usize = 0,
    held: bool = false,
    rate: f32 = 48000,
    noise: d.Noise = .{},
    fade: f32 = 0,
    ramp: f32 = 0,
    filter: d.Svf = .{},
    setup: d.Svf.Setup = .{},
    const grids = [_]f32{ 0.0625, 0.125, 1.0 / 6.0, 0.25, 1.0 / 3.0, 0.5, 1 };
    pub const info = Info{ .name = "Rattlesnake", .what = "Stutter", .words = "beat repeat glitch slices", .cv = "Hold", .whole = true, .params = &.{
        d.choice("INTERVAL", &.{ "1/4", "1/2", "1 bar", "2 bars", "4 bars" }, 2),         d.range("OFFSET", 0, 15, 12),            d.range("GATE", 1, 16, 4),
        d.choice("GRID", &.{ "1/64", "1/32", "1/16T", "1/16", "1/8T", "1/8", "1/4" }, 3), d.knob("VARY", 0),                       d.knob("CHANCE", 100),
        d.range("PITCH", -12, 0, 0),                                                      d.knob("SINK", 0),                       d.knob("DECAY", 0),
        d.choice("OUT", &.{ "Insert", "Mix", "Gate" }, 0),                                d.curved("HIGH CUT", 200, 20000, 20000), d.knob("LEVEL", 100),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !BeatRepeat {
        return .{ .line = try .init(alloc, rate * 6.2) };
    }
    pub fn deinit(s: *BeatRepeat, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
    }
    pub fn begin(s: *BeatRepeat, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        s.interval = ([_]f64{ 1, 2, 4, 8, 16 })[p.pick("INTERVAL")];
        s.offset = p.get("OFFSET") / 4;
        s.gate = p.get("GATE") / 4;
        s.grid = p.pick("GRID");
        s.vary = p.part("VARY");
        s.chance = p.part("CHANCE");
        s.speed = @exp2(p.get("PITCH") / 12);
        s.sink = p.part("SINK");
        s.decay = 1 - p.part("DECAY");
        s.kind = p.pick("OUT");
        s.level = p.part("LEVEL");
        s.setup = if (d.open(p.get("HIGH CUT"))) .{} else .init(.low, p.get("HIGH CUT"), std.math.sqrt1_2, 0, c.rate);
        s.ramp = 1 / (0.002 * c.rate);
        s.step = c.tempo / 60 / c.rate;
        if (c.playing) {
            // The song jumped, so the place it was at does not count.
            if (@abs(c.position - s.beats) > 0.01) s.fresh = true;
            s.beats = c.position;
        }
    }
    fn trigger(s: *BeatRepeat, hold: bool) void {
        var grid = s.grid;
        if (s.vary > 0) {
            const by = s.noise.next() * s.vary * 3.5;
            grid = @intFromFloat(std.math.clamp(@round(@as(f32, @floatFromInt(grid)) + by), 0, @as(f32, grids.len - 1)));
        }
        const most = s.line.most();
        s.slice = @intFromFloat(std.math.clamp(@round(grids[grid] / @as(f32, @floatCast(s.step))), 32, @as(f32, @floatFromInt(s.line.data.len / 2))));
        s.length = if (hold) std.math.maxInt(usize) else @intFromFloat(@min(most - 64, s.gate / s.step));
        s.now = 0;
    }
    pub fn tick(s: *BeatRepeat, x: Pair, _: Pair, cv: f32) Pair {
        s.line.push(x);
        // Which interval this is, counted from the place where they begin.
        const at: i64 = @intFromFloat(@floor((s.beats - @mod(s.offset, s.interval)) / s.interval + 0.0000001));
        s.beats += s.step;
        const hold = cv >= 0.5;
        if (hold and !s.held) s.trigger(true) else if (!hold and s.held) s.now = null;
        s.held = hold;
        if (at != s.last and !s.fresh and !hold and (s.noise.next() + 1) / 2 < s.chance) s.trigger(false);
        s.last = at;
        s.fresh = false;
        if (s.now) |now| if (now >= s.length) {
            s.now = null;
        };
        const on = s.now != null;
        s.fade = std.math.clamp(s.fade + if (on) s.ramp else -s.ramp, 0, 1);
        var y = both(0);
        if (s.now) |now| {
            const turn = now / s.slice;
            const place = now % s.slice;
            const n: f32 = @floatFromInt(@min(turn, 1000));
            const speed = @max(0.0625, s.speed * @exp2(-s.sink * n * 0.25));
            const into = @as(f32, @floatFromInt(place)) * speed;
            // The slice moves back with every frame, until it leaves the memory.
            const back = @as(f32, @floatFromInt(now)) - into;
            if (back > s.line.most()) {
                // Held for long, it catches a new slice.
                s.now = 0;
                y = x;
            } else {
                y = s.line.read(back);
                // Joins are faded, for a slice rarely ends where it began.
                const edge = @min(@as(f32, @floatFromInt(place)), @as(f32, @floatFromInt(s.slice - place))) * s.ramp;
                if (turn > 0 or place > s.slice / 2) y *= both(@min(1, edge));
                y *= both(std.math.pow(f32, s.decay, n));
                s.now = now + 1;
            }
            y = s.filter.tick(&s.setup, y);
        }
        const wet = y * both(s.fade * s.level);
        return switch (s.kind) {
            0 => x * both(1 - s.fade) + wet,
            1 => x + wet,
            else => wet,
        };
    }
};
