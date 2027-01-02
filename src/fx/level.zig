//! Effects that work on the level: utility, compressor, gate, limiter,
//! multiband dynamics and drum bus.
const std = @import("std");
const d = @import("dsp.zig");
const bands = @import("bands.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;

pub const Utility = struct {
    gain: f32 = 1,
    sides: Pair = both(1),
    flip: Pair = both(1),
    width: f32 = 1,
    source: usize = 0,
    deep: bool = false,
    still: bool = false,
    bass: d.Svf = .{},
    bass_setup: d.Svf.Setup = .{},
    steady: Pair = both(0),
    creep: f32 = 0,
    pub const info = Info{ .name = "Compass", .what = "Level and width", .words = "utility gain volume pan stereo mono phase", .cv = "Gain", .params = &.{
        d.tenths("GAIN DB", -600, 350, 0), d.range("WIDTH", 0, 400, 100),                               d.range("PAN", -100, 100, 0),
        d.toggle("BASS MONO", false),      d.curved("BASS HZ", 50, 500, 120),                           d.choice("SOURCE", &.{ "Stereo", "Left", "Right", "Swap" }, 0),
        d.toggle("NO DC", false),          d.choice("INVERT", &.{ "Off", "Left", "Right", "Both" }, 0),
    } };
    pub fn begin(u: *Utility, p: Reader(info.params), c: *const Clock) void {
        u.gain = if (p.get("GAIN DB") <= -60) 0 else p.gain("GAIN DB");
        const pan = p.part("PAN");
        u.sides = .{ @min(1, 1 - pan), @min(1, 1 + pan) };
        u.width = p.part("WIDTH");
        u.source = p.pick("SOURCE");
        u.deep = p.on("BASS MONO");
        u.still = p.on("NO DC");
        const flip = p.pick("INVERT");
        u.flip = .{ if (flip & 1 != 0) -1 else 1, if (flip & 2 != 0) -1 else 1 };
        u.bass_setup = .init(.high, p.get("BASS HZ"), std.math.sqrt1_2, 0, c.rate);
        u.creep = d.corner(5, c.rate);
    }
    pub fn tick(u: *Utility, in: Pair, _: Pair, cv: f32) Pair {
        var x: Pair = switch (u.source) {
            1 => both(in[0]),
            2 => both(in[1]),
            3 => d.swap(in),
            else => in,
        };
        x *= u.flip;
        if (u.still) {
            u.steady += (x - u.steady) * both(u.creep);
            x -= u.steady;
        }
        const mid = (x[0] + x[1]) * 0.5;
        var side = (x[0] - x[1]) * 0.5 * u.width;
        if (u.deep) side = u.bass.tick(&u.bass_setup, both(side))[0];
        const gain = if (cv == 0) u.gain else u.gain * d.linear(cv * 24);
        return Pair{ mid + side, mid - side } * u.sides * both(gain);
    }
};

pub const Compressor = struct {
    threshold: f32 = 0,
    slope: f32 = 0,
    knee: f32 = 0,
    attack: f32 = 1,
    release: f32 = 1,
    average: f32 = 0,
    gain: f32 = 0,
    root: bool = false,
    sided: bool = false,
    key: d.Svf = .{},
    key_setup: d.Svf.Setup = .{},
    square: f32 = 0,
    held: f32 = 0,
    reduction: f32 = 0,
    env: f32 = 0,
    /// All that follows is only used once one of the later knobs is turned.
    wide: bool = false,
    work: Work = .presses,
    ratio: f32 = 1,
    furthest: f32 = 60,
    hold: u32 = 0,
    automatic: bool = false,
    back: bool = false,
    link: f32 = 1,
    top: d.Svf = .{},
    top_setup: ?d.Svf.Setup = null,
    squares: Pair = both(0),
    /// What is added to each side in dB, quickly and slowly, and how long it stays.
    moves: [2]f32 = @splat(0),
    stays: [2]f32 = @splat(0),
    slow: [2]f32 = @splat(0),
    left: [2]u32 = @splat(0),
    slows: [2]f32 = @splat(1),
    pub const info = Info{ .name = "Boa", .what = "Compressor", .words = "dynamics sidechain ducking expander upward downward feedback", .side = "Side", .cv = "Thresh", .env = "Reduce", .mix = 100, .params = &.{
        d.tenths("THRESH", -600, 0, -180),      d.fine("RATIO", 10, 1000, 40),                 d.fine("ATTACK", 1, 5000, 100),
        d.curved("RELEASE", 5, 3000, 120),      d.range("KNEE", 0, 24, 6),                     d.tenths("GAIN DB", -240, 360, 0),
        d.toggle("MAKEUP", true),               d.choice("DETECT", &.{ "Peak", "RMS" }, 0),    d.curved("KEY CUT", 20, 2000, 20),
        d.choice("DOES", &works, 0),            d.tenths("RANGE DB", 0, 600, 600),             d.range("HOLD MS", 0, 500, 0),
        d.toggle("AUTO", false),                d.choice("LISTENS", &.{ "Ahead", "Back" }, 0), d.knob("LINK", 100),
        d.curved("KEY TOP", 200, 20000, 20000),
    } };
    pub const Work = enum { presses, lifts_quiet, drops_quiet, lifts_loud };
    const works = [_][]const u8{ "Presses", "Lifts quiet", "Drops quiet", "Lifts loud" };
    /// How many dB are added at a level, below nothing where it is turned down.
    pub fn gives(work: Work, level: f32, threshold: f32, ratio: f32, knee: f32) f32 {
        const over = switch (work) {
            .presses, .lifts_loud => level - threshold,
            .lifts_quiet, .drops_quiet => threshold - level,
        };
        const by = if (2 * over <= -knee) 0 else if (2 * over < knee) (over + knee / 2) * (over + knee / 2) / (2 * knee) else over;
        const gentle = if (ratio > 99) 1 else 1 - 1 / ratio;
        return switch (work) {
            .presses => -by * gentle,
            .lifts_quiet => by * gentle,
            .drops_quiet => -by * (ratio - 1),
            .lifts_loud => by * (ratio - 1),
        };
    }
    pub fn begin(s: *Compressor, p: Reader(info.params), c: *const Clock) void {
        s.threshold = p.get("THRESH");
        // The end of the knob is a limiter.
        s.slope = if (p.get("RATIO") > 99) 1 else 1 - 1 / p.get("RATIO");
        s.knee = p.get("KNEE");
        s.attack = d.reach(p.get("ATTACK"), c.rate);
        s.release = d.reach(p.get("RELEASE"), c.rate);
        s.average = d.reach(10, c.rate);
        // Half of what a signal at full level loses.
        s.gain = p.get("GAIN DB") + if (p.on("MAKEUP")) -s.threshold * s.slope * 0.5 else 0;
        s.root = p.pick("DETECT") == 1;
        s.sided = c.sided;
        s.key_setup = .init(.high, p.get("KEY CUT"), std.math.sqrt1_2, 0, c.rate);
        s.work = @fromBackingInt(@intCast(p.pick("DOES")));
        s.furthest = p.get("RANGE DB");
        s.automatic = p.on("AUTO");
        s.back = p.on("LISTENS");
        s.link = p.part("LINK");
        const wide = s.work != .presses or s.furthest < 60 or p.get("HOLD MS") > 0 or s.automatic or s.back or s.link < 1 or !d.open(p.get("KEY TOP"));
        // It goes on from where the other way of working has been.
        if (wide and !s.wide) {
            s.moves = @splat(-s.reduction);
            s.stays = @splat(-s.held);
            s.squares = both(s.square);
        } else if (!wide and s.wide) {
            s.reduction = @max(0, -@min(s.moves[0], s.moves[1]));
            s.held = @max(0, -@min(s.stays[0], s.stays[1]));
        }
        s.wide = wide;
        if (!wide) return;
        s.ratio = p.get("RATIO");
        s.hold = @intFromFloat(p.get("HOLD MS") * c.rate / 1000);
        s.top_setup = if (d.open(p.get("KEY TOP"))) null else .init(.low, p.get("KEY TOP"), std.math.sqrt1_2, 0, c.rate);
        s.slows = .{ d.reach(@max(120, 8 * p.get("ATTACK")), c.rate), d.reach(p.get("RELEASE") * 10, c.rate) };
        if (s.work != .presses) s.gain = p.get("GAIN DB");
    }
    fn widely(s: *Compressor, x: Pair, side: Pair, cv: f32) Pair {
        var key = s.key.tick(&s.key_setup, if (s.sided) side else x);
        if (s.top_setup) |*t| key = s.top.tick(t, key);
        var heard = @abs(key);
        if (s.root) {
            s.squares += (key * key - s.squares) * both(s.average);
            heard = @sqrt(@max(both(0), s.squares));
        }
        const levels = [2]f32{ d.decibels(heard[0]), d.decibels(heard[1]) };
        const loudest = @max(levels[0], levels[1]);
        var gains: [2]f32 = undefined;
        for (&s.moves, &s.stays, &s.slow, &s.left, levels, &gains) |*m, *stays, *slow, *left, level, *g| {
            const now = level + (loudest - level) * s.link;
            var want = gives(s.work, now - cv * 24, s.threshold, s.ratio, s.knee);
            // What is nearly silent is not lifted, or it would be noise.
            if (s.work == .lifts_quiet) want *= std.math.clamp((now + 90) / 20, 0, 1);
            want = std.math.clamp(want, -s.furthest, s.furthest);
            // What a loud sound asks for holds at once, and is let go of slowly. The
            // attack only rounds that off.
            const down = s.work == .presses or s.work == .lifts_quiet;
            if (if (down) want <= stays.* else want >= stays.*) {
                stays.* = want;
                left.* = s.hold;
            } else if (left.* > 0) left.* -= 1 else stays.* += (want - stays.*) * s.release;
            var share = s.attack;
            if (s.back and s.work == .presses and stays.* < m.*) {
                // It hears itself, and so it turns faster the higher the ratio.
                const pull = @min(99, s.ratio) - 1;
                share = share * (1 + pull) / (1 + share * pull);
            }
            m.* += (stays.* - m.*) * share;
            slow.* += (want - slow.*) * if (@abs(want) > @abs(slow.*)) s.slows[0] else s.slows[1];
            // Single peaks are let go of soon, and what stays loud slowly.
            g.* = if (s.automatic and s.work == .presses) @min(m.*, 0.8 * slow.*) else m.*;
        }
        s.env = @min(1, @max(@abs(gains[0]), @abs(gains[1])) / 24);
        return x * Pair{ d.linear(s.gain + gains[0]), d.linear(s.gain + gains[1]) };
    }
    pub fn tick(s: *Compressor, x: Pair, side: Pair, cv: f32) Pair {
        if (s.wide) return s.widely(x, side, cv);
        const key = s.key.tick(&s.key_setup, if (s.sided) side else x);
        const level = if (s.root) blk: {
            const power = key * key;
            s.square += ((power[0] + power[1]) * 0.5 - s.square) * s.average;
            break :blk d.decibels(@sqrt(@max(0, s.square)));
        } else d.decibels(d.loudest(key));
        const over = level - s.threshold - cv * 24;
        const target = s.slope * if (2 * over <= -s.knee) 0 else if (2 * over < s.knee) (over + s.knee / 2) * (over + s.knee / 2) / (2 * s.knee) else over;
        s.held = @max(target, s.held + (target - s.held) * s.release);
        s.reduction += (s.held - s.reduction) * s.attack;
        s.env = @min(1, s.reduction / 24);
        return x * both(d.linear(s.gain - s.reduction));
    }
};

pub const Gate = struct {
    open: bool = false,
    opens: f32 = 0,
    closes: f32 = 0,
    attack: f32 = 1,
    release: f32 = 1,
    hold: f32 = 0,
    left: f32 = 0,
    floor: f32 = 0,
    flip: bool = false,
    sided: bool = false,
    key: d.Svf = .{},
    key_setup: d.Svf.Setup = .{},
    peak: f32 = 0,
    fall: f32 = 0,
    env: f32 = 0,
    pub const info = Info{ .name = "Drawbridge", .what = "Gate", .words = "noise gate sidechain", .side = "Side", .cv = "Thresh", .env = "Open", .params = &.{
        d.tenths("THRESH", -800, 0, -300), d.range("RETURN", 0, 24, 3),       d.fine("ATTACK", 1, 1000, 5),
        d.curved("HOLD", 1, 1000, 20),     d.curved("RELEASE", 1, 3000, 80),  d.range("FLOOR", -80, 0, -80),
        d.toggle("FLIP", false),           d.curved("KEY CUT", 20, 2000, 20),
    } };
    pub fn begin(s: *Gate, p: Reader(info.params), c: *const Clock) void {
        s.opens = p.gain("THRESH");
        s.closes = s.opens * d.linear(-p.get("RETURN"));
        s.attack = d.reach(p.get("ATTACK"), c.rate);
        s.release = d.reach(p.get("RELEASE"), c.rate);
        s.hold = p.get("HOLD") * c.rate / 1000;
        s.floor = if (p.get("FLOOR") <= -80) 0 else p.gain("FLOOR");
        s.flip = p.on("FLIP");
        s.sided = c.sided;
        s.fall = 1 - d.reach(5, c.rate);
        s.key_setup = .init(.high, p.get("KEY CUT"), std.math.sqrt1_2, 0, c.rate);
    }
    pub fn tick(s: *Gate, x: Pair, side: Pair, cv: f32) Pair {
        s.peak = @max(d.loudest(s.key.tick(&s.key_setup, if (s.sided) side else x)), s.peak * s.fall);
        const move = if (cv == 0) 1 else d.linear(cv * 24);
        if (s.peak >= s.opens * move) {
            s.open = true;
            s.left = s.hold;
        } else if (s.peak < s.closes * move) {
            if (s.left > 0) s.left -= 1 else s.open = false;
        }
        const target: f32 = if (s.open != s.flip) 1 else 0;
        s.env += (target - s.env) * if (target > s.env) s.attack else s.release;
        return x * both(s.floor + (1 - s.floor) * s.env);
    }
};

/// Looks ahead, so that no peak passes the ceiling and none has to be cut off.
pub const Limiter = struct {
    line: d.Line,
    /// The gains of the last frames that nothing lower has come after.
    queue: []Low,
    first: usize = 0,
    count: usize = 0,
    ramp: []f32,
    ramp_at: usize = 0,
    sum: f64 = 0,
    now: u32 = 0,
    look: u32 = 0,
    gain: f32 = 1,
    ceiling: f32 = 1,
    release: f32 = 1,
    follow: f32 = 1,
    env: f32 = 0,
    between: d.Peaks = .{},
    exact: bool = false,
    /// With an automatic release, what has been asked for over a longer while.
    program: f32 = 1,
    program_down: f32 = 1,
    program_up: f32 = 1,
    automatic: bool = false,
    three: Three = .{},
    loud: [3]f32 = @splat(0),
    taken: [3]f32 = @splat(1),
    attacks: [3]f32 = @splat(1),
    releases: [3]f32 = @splat(1),
    split: f32 = 0,
    const Three = bands.Bank(&.{ 120, 2500 });
    const Low = struct { gain: f32, at: u32 };
    pub const info = Info{ .name = "Firmament", .what = "Limiter", .words = "ceiling maximizer loud", .env = "Reduce", .params = &.{
        d.tenths("GAIN DB", 0, 360, 0),                                                                   d.tenths("CEILING", -240, 0, -3), d.curved("RELEASE", 1, 3000, 100), .{ .name = "LOOK", .max = 2, .initial = 0, .labels = &.{ "1.5 ms", "3 ms", "6 ms" }, .fixed = true },
        .{ .name = "PEAKS", .max = 1, .initial = 0, .labels = &.{ "Frames", "Between" }, .fixed = true }, d.toggle("AUTO", false),          d.knob("SPLIT", 0),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Limiter {
        const most: usize = @intFromFloat(@ceil(rate * 0.006) + 3 + d.Peaks.delay);
        var line = try d.Line.init(alloc, @floatFromInt(most));
        errdefer line.deinit(alloc);
        const queue = try alloc.alloc(Low, most);
        errdefer alloc.free(queue);
        return .{ .line = line, .queue = queue, .ramp = try alloc.alloc(f32, most) };
    }
    pub fn deinit(s: *Limiter, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
        alloc.free(s.queue);
        alloc.free(s.ramp);
    }
    pub fn begin(s: *Limiter, p: Reader(info.params), c: *const Clock) void {
        s.gain = p.gain("GAIN DB");
        s.ceiling = p.gain("CEILING");
        s.release = d.reach(p.get("RELEASE"), c.rate);
        s.exact = p.on("PEAKS");
        s.automatic = p.on("AUTO");
        if (s.automatic) {
            // Single peaks are let go of soon, and what stays loud slowly.
            s.release = d.reach(p.get("RELEASE") * 0.3, c.rate);
            s.program_down = d.reach(60, c.rate);
            s.program_up = d.reach(p.get("RELEASE") * 6, c.rate);
        }
        s.split = p.part("SPLIT");
        if (s.split > 0) {
            s.three.set(c.rate);
            // A low band moves no faster than its wave does.
            for (&s.attacks, &s.releases, 0..) |*a, *r, k| {
                const hz = Three.middle(k);
                a.* = d.reach(@max(0.2, 250 / hz), c.rate);
                r.* = d.reach(20 + 4000 / hz, c.rate);
            }
        }
        const look = ahead(p, c.rate);
        if (look == s.look) return;
        s.look = look;
        s.count = 0;
        s.ramp_at = 0;
        @memset(s.ramp, s.follow);
        s.sum = @as(f64, s.follow) * @as(f64, @floatFromInt(look));
    }
    fn ahead(p: Reader(info.params), rate: f32) u32 {
        const ms = [_]f32{ 1.5, 3, 6 };
        return @intFromFloat(@max(1, @round(ms[p.pick("LOOK")] * rate / 1000)));
    }
    pub fn behind(p: Reader(info.params), rate: f32) u32 {
        return ahead(p, rate) - 1 + if (p.on("PEAKS")) @as(u32, d.Peaks.delay) else 0;
    }
    pub fn tick(s: *Limiter, in: Pair, _: Pair, _: f32) Pair {
        var x = in * both(s.gain);
        if (s.split > 0) x = s.spread(x);
        // What the wave does between the frames is known a little later.
        const peak = if (s.exact) d.loudest(s.between.next(x)) else d.loudest(x);
        const want = if (peak > s.ceiling) s.ceiling / peak else 1;
        s.now +%= 1;
        const n = s.queue.len;
        if (s.count > 0 and s.now -% s.queue[s.first].at >= s.look) {
            s.first = (s.first + 1) % n;
            s.count -= 1;
        }
        while (s.count > 0 and s.queue[(s.first + s.count - 1) % n].gain >= want) s.count -= 1;
        s.queue[(s.first + s.count) % n] = .{ .gain = want, .at = s.now };
        s.count += 1;
        const low = s.queue[s.first].gain;
        s.follow = if (low < s.follow) low else s.follow + (low - s.follow) * s.release;
        if (s.automatic) {
            s.program += (low - s.program) * if (low < s.program) s.program_down else s.program_up;
            s.follow = @min(s.follow, s.program);
        }
        // The mean of this many frames is a ramp that arrives with the peak.
        s.sum += @as(f64, s.follow) - s.ramp[s.ramp_at];
        s.ramp[s.ramp_at] = s.follow;
        s.ramp_at = (s.ramp_at + 1) % s.look;
        const gain: f32 = @floatCast(s.sum / @as(f64, @floatFromInt(s.look)));
        s.env = std.math.clamp(-d.decibels(gain) / 24, 0, 1);
        s.line.push(x);
        return d.limit(s.line.tap(s.look - 1 + if (s.exact) @as(usize, d.Peaks.delay) else 0) * both(gain), s.ceiling);
    }
    /// Where the three together would go over, the loudest of them gives way first, so
    /// that a kick does not take the cymbals down with it. What is still over is for
    /// the limiter behind this.
    fn spread(s: *Limiter, x: Pair) Pair {
        const parts = s.three.split(x);
        var sum: f32 = 0;
        for (parts, &s.loud) |y, *loud| {
            loud.* = @max(d.loudest(y), loud.* * 0.9995);
            sum += loud.*;
        }
        // The level that all have to stay under, so that they add up to the ceiling.
        var level: f32 = 1e9;
        if (sum > s.ceiling) {
            var sorted = s.loud;
            std.mem.sort(f32, &sorted, {}, std.sort.asc(f32));
            var left = s.ceiling;
            for (sorted, 0..) |v, i| {
                const share = left / @as(f32, @floatFromInt(3 - i));
                if (v >= share) {
                    level = share;
                    break;
                }
                left -= v;
            }
        }
        var change = both(0);
        for (parts, s.loud, &s.taken, s.attacks, s.releases) |y, loud, *taken, attack, release| {
            const want = 1 - s.split * (1 - @min(1, level / @max(1e-6, loud)));
            taken.* += (want - taken.*) * if (want < taken.*) attack else release;
            change += y * both(taken.* - 1);
        }
        return x + change;
    }
};

/// Pushes each of three bands down from above and up from below.
pub const Multiband = struct {
    split: d.Split = .{},
    setup: d.Split.Setup = .{},
    power: [3]f32 = @splat(0),
    down: [3]f32 = @splat(0),
    up: [3]f32 = @splat(-80),
    gain: [3]f32 = @splat(1),
    press: f32 = 0,
    lift: f32 = 0,
    amount: f32 = 1,
    attack: [3]f32 = @splat(1),
    release: [3]f32 = @splat(1),
    in: f32 = 1,
    out: f32 = 1,
    pub const info = Info{ .name = "Chimera", .what = "3-band compressor", .words = "multiband dynamics upward downward", .cv = "Amount", .params = &.{
        d.knob("AMOUNT", 50),            d.curved("LOW HZ", 40, 1000, 120), d.curved("HIGH HZ", 1000, 12000, 2500),
        d.knob("PRESS", 75),             d.knob("LIFT", 60),                d.curved("TIME", 10, 1000, 100),
        d.tenths("IN DB", -240, 240, 0), d.tenths("OUT DB", -240, 240, 0),  d.range("LOW DOWN", -60, 0, -26),
        d.range("LOW UP", -80, 0, -38),  d.tenths("LOW DB", -240, 240, 0),  d.range("MID DOWN", -60, 0, -26),
        d.range("MID UP", -80, 0, -38),  d.tenths("MID DB", -240, 240, 0),  d.range("HIGH DOWN", -60, 0, -30),
        d.range("HIGH UP", -80, 0, -40), d.tenths("HIGH DB", -240, 240, 0),
    } };
    pub fn begin(s: *Multiband, p: Reader(info.params), c: *const Clock) void {
        s.setup = .init(p.get("LOW HZ"), p.get("HIGH HZ"), c.rate);
        s.amount = p.part("AMOUNT");
        s.press = p.part("PRESS");
        s.lift = p.part("LIFT");
        s.in = p.gain("IN DB");
        s.out = p.gain("OUT DB");
        s.down = .{ p.get("LOW DOWN"), p.get("MID DOWN"), p.get("HIGH DOWN") };
        s.up = .{ p.get("LOW UP"), p.get("MID UP"), p.get("HIGH UP") };
        s.gain = .{ p.gain("LOW DB"), p.gain("MID DB"), p.gain("HIGH DB") };
        const time = p.part("TIME");
        for (&s.attack, &s.release, [_]f32{ 48, 22, 13 }, [_]f32{ 280, 280, 130 }) |*a, *r, ms, back| {
            a.* = d.reach(ms * time, c.rate);
            r.* = d.reach(back * time, c.rate);
        }
    }
    pub fn tick(s: *Multiband, x: Pair, _: Pair, cv: f32) Pair {
        const parts = s.split.tick(&s.setup, x * both(s.in));
        const amount = std.math.clamp(s.amount + cv, 0, 1);
        var out = both(0);
        for (parts, 0..) |band, i| {
            const now = @reduce(.Add, band * band);
            s.power[i] += (now - s.power[i]) * if (now > s.power[i]) s.attack[i] else s.release[i];
            const level = d.decibels(@sqrt(s.power[i]));
            const over = @max(0, level - s.down[i]);
            // Silence must not turn into noise, so the lift ends far below.
            const under = @max(0, s.up[i] - level) * std.math.clamp((level + 90) / 20, 0, 1);
            const change = @min(36, under * s.lift) - over * s.press;
            out += band * both(s.gain[i] * d.linear(change * amount));
        }
        return out * both(s.out);
    }
};

pub const DrumBus = struct {
    twice: d.Twice = .{},
    drive: f32 = 1,
    kind: usize = 0,
    crunch: f32 = 0,
    top: d.Svf = .{},
    top_setup: d.Svf.Setup = .{},
    damp: d.Svf = .{},
    damp_setup: d.Svf.Setup = .{},
    fast: f32 = 0,
    slow: f32 = 0,
    rates: [3]f32 = @splat(1),
    punch: f32 = 0,
    squeeze: bool = false,
    reduction: f32 = 0,
    squeeze_rates: [2]f32 = @splat(1),
    boom: f32 = 0,
    deep: d.Svf = .{},
    deep_setup: d.Svf.Setup = .{},
    ring: d.Svf = .{},
    ring_setup: d.Svf.Setup = .{},
    out: f32 = 1,
    pub const info = Info{ .name = "Stampede", .what = "Drum punch", .words = "drum bus buss drive boom crunch", .cv = "Boom", .params = &.{
        d.knob("DRIVE", 20),                    d.choice("TYPE", &.{ "Soft", "Medium", "Hard" }, 0), d.knob("CRUNCH", 10),
        d.curved("DAMP HZ", 500, 20000, 20000), d.range("TRANSIENT", -100, 100, 20),                 d.knob("BOOM", 0),
        d.curved("BOOM HZ", 30, 120, 50),       d.curved("BOOM MS", 50, 3000, 400),                  d.toggle("SQUEEZE", false),
        d.tenths("OUT DB", -240, 120, 0),
    } };
    pub fn begin(s: *DrumBus, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("TYPE");
        s.drive = d.linear(p.part("DRIVE") * 30);
        s.crunch = p.part("CRUNCH");
        s.top_setup = .init(.high, 1800, std.math.sqrt1_2, 0, c.rate);
        s.damp_setup = if (d.open(p.get("DAMP HZ"))) .{} else .init(.low, p.get("DAMP HZ"), std.math.sqrt1_2, 0, c.rate);
        s.rates = .{ d.reach(0.5, c.rate), d.reach(25, c.rate), d.reach(60, c.rate) };
        s.punch = p.part("TRANSIENT");
        s.squeeze = p.on("SQUEEZE");
        s.squeeze_rates = .{ d.reach(8, c.rate), d.reach(90, c.rate) };
        s.boom = p.part("BOOM");
        const hz = p.get("BOOM HZ");
        s.deep_setup = .init(.low, 120, std.math.sqrt1_2, 0, c.rate);
        // A resonance that falls by 60 dB in this time.
        s.ring_setup = .init(.band, hz, @max(0.7, std.math.pi * hz * p.get("BOOM MS") / 1000 / 6.9), 0, c.rate);
        s.out = p.gain("OUT DB");
    }
    fn shape(s: *DrumBus, x: Pair) Pair {
        const y = x * both(s.drive);
        return switch (s.kind) {
            0 => y / @sqrt(both(1) + y * y),
            1 => d.tanh(y * both(1.3)),
            else => d.limit(y * both(1.6), 1),
        };
    }
    pub fn tick(s: *DrumBus, in: Pair, _: Pair, cv: f32) Pair {
        var x = in;
        if (s.squeeze) {
            const over = @max(0, d.decibels(d.loudest(x)) + 20) * 0.6;
            s.reduction += (over - s.reduction) * s.squeeze_rates[if (over > s.reduction) 0 else 1];
            x *= both(d.linear(5 - s.reduction));
        }
        const low = s.deep.tick(&s.deep_setup, x);
        x = s.twice.run(x, s, shape);
        if (s.crunch > 0) {
            const top = s.top.tick(&s.top_setup, x);
            x += (d.tanh(top * both(1 + 9 * s.crunch)) - top) * both(s.crunch * 0.6);
        }
        // The fast follower runs ahead of the slow one while a sound begins.
        const peak = d.loudest(x);
        s.fast += (peak - s.fast) * s.rates[if (peak > s.fast) 0 else 2];
        s.slow += (peak - s.slow) * s.rates[if (peak > s.slow) 1 else 2];
        const start = std.math.clamp((s.fast - s.slow) / (s.fast + 0.0001), 0, 1);
        // Upwards the start grows, downwards the tail fades.
        const gain = if (s.punch >= 0) 1 + s.punch * start * 1.5 else 1 + s.punch * (1 - start) * 0.85;
        x = s.damp.tick(&s.damp_setup, x * both(gain));
        const boom = std.math.clamp(s.boom + cv, 0, 1);
        const deep = d.tanh(s.ring.tick(&s.ring_setup, low * both(6)));
        return (x + deep * both(boom)) * both(s.out);
    }
    pub fn behind(_: Reader(info.params), _: f32) u32 {
        return d.Twice.delay;
    }
};
