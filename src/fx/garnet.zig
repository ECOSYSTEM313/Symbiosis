//! Garnet: grinds a sound into its single waves, after the wavesets of Trevor Wishart. A
//! wave goes from one place where the sound rises through nothing to the next. Each is
//! then held, left out, turned around, swapped for one of a moment ago or for a plain tone
//! of the same length. What is changed always fills the time of what was there, so
//! nothing gets later or longer. It has to know a whole wave first, which takes a while.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Garnet = @This();

pub const Mode = enum {
    hold,
    drop,
    turn,
    scramble,
    sine,
    square,
    overtones,
    even,
    pub const names = [_][]const u8{ "Hold", "Leave out", "Turn", "Scramble", "Sine", "Square", "Overtones", "Even" };
};
pub const info = d.Info{ .name = "Garnet", .what = "Wave grinder", .words = "waveset wishart cycle repeat glitch distortion reverse omit substitute grit csound cdp zero crossing", .cv = "Chance", .mix = 100, .params = &.{
    d.choice("MODE", &Mode.names, 0),     d.range("GROUP", 1, 32, 4), d.knob("CHANCE", 100),
    d.curved("TOP HZ", 100, 12000, 2000), d.knob("STRENGTH", 100),    d.tenths("OUT DB", -240, 240, 0),
} };
/// The longest wave there is, in hertz.
const lowest = 25;
/// Waves that it remembers.
const kept = 8;
/// Frames in which a step at an edge is smoothed.
const seam = 48;

const Wave = struct { frames: []Pair, len: usize = 0 };

/// What came in, and what goes out, by the frame that it came in.
past: []Pair,
out: []Pair,
mask: usize,
longest: usize,
memory: []Pair,
waves: [kept]Wave = undefined,
newest: usize = 0,
known: usize = 0,
held: usize = 0,
now: usize = 0,
/// Where the wave began that is not over yet.
from: usize = 0,
before: f32 = 0,
/// How far the last frame that went out was from what came in.
off: Pair = both(0),
end: Pair = both(0),
count: u32 = 0,
treated: bool = false,
noise: d.Noise = .{ .state = 0x6a27e7 },
level: f32 = 0,
fade: f32 = 1,

mode: Mode = .hold,
group: u32 = 4,
chance: f32 = 1,
strength: f32 = 1,
shortest: usize = 1,
gain: f32 = 1,
push: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Garnet {
    const longest = lateBy(rate) - 1;
    const room = try std.math.ceilPowerOfTwo(usize, 2 * longest + 4);
    const past = try alloc.alloc(Pair, room);
    errdefer alloc.free(past);
    const out = try alloc.alloc(Pair, room);
    errdefer alloc.free(out);
    const memory = try alloc.alloc(Pair, kept * longest);
    @memset(past, both(0));
    @memset(out, both(0));
    @memset(memory, both(0));
    // The spare ends of the rings are read before anything was written there.
    var s = Garnet{ .past = past, .out = out, .mask = room - 1, .longest = longest, .memory = memory, .now = room, .from = room, .fade = d.reach(200, 100) };
    for (&s.waves, 0..) |*w, i| w.* = .{ .frames = memory[i * longest ..][0..longest] };
    return s;
}
pub fn deinit(s: *Garnet, alloc: std.mem.Allocator) void {
    alloc.free(s.past);
    alloc.free(s.out);
    alloc.free(s.memory);
}
fn lateBy(rate: f32) usize {
    return @as(usize, @intFromFloat(@ceil(rate / lowest))) + 1;
}
pub fn behind(_: Reader(info.params), rate: f32) u32 {
    return @intCast(lateBy(rate));
}
pub fn begin(s: *Garnet, p: Reader(info.params), c: *const Clock) void {
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    s.group = @intFromFloat(@max(1, @round(p.get("GROUP"))));
    s.chance = p.part("CHANCE");
    s.strength = p.part("STRENGTH");
    s.shortest = @intFromFloat(@max(1, c.rate / p.get("TOP HZ")));
    s.gain = p.gain("OUT DB");
}
/// The wave that ends here, `long` frames.
fn close(s: *Garnet) void {
    const long = s.now - s.from;
    s.newest = (s.newest + 1) % kept;
    const own = &s.waves[s.newest];
    own.len = long;
    var sum: f32 = 0;
    for (own.frames[0..long], 0..) |*y, i| {
        y.* = s.past[(s.from + i) & s.mask];
        sum += @reduce(.Add, y.* * y.*);
    }
    s.known = @min(kept, s.known + 1);
    const loud = @sqrt(sum / @as(f32, @floatFromInt(2 * long)));
    // Follows the loudest of the last waves down.
    s.level = @max(loud, s.level * std.math.pow(f32, 0.5, @as(f32, @floatFromInt(long)) / @as(f32, @floatFromInt(4 * s.longest))));
    const first = s.count == 0;
    if (first) {
        s.treated = (s.noise.next() + 1) * 0.5 < std.math.clamp(s.chance + s.push, 0, 1);
        s.held = s.newest;
    }
    s.count += 1;
    if (s.count >= s.group) s.count = 0;
    // A wave that is held is not written over while it is needed.
    var source = &s.waves[s.newest];
    if (s.treated) switch (s.mode) {
        .hold => source = &s.waves[s.held],
        .scramble => {
            const back: usize = @intFromFloat((s.noise.next() + 1) * 0.5 * @as(f32, @floatFromInt(s.known)));
            source = &s.waves[(s.newest + kept - @min(back, s.known - 1)) % kept];
        },
        else => {},
    };
    const n: f32 = @floatFromInt(long);
    const copies = @max(1, @round(n / @as(f32, @floatFromInt(@max(1, source.len)))));
    const work = Work{
        .own = own.frames[0..long],
        .source = source.frames[0..source.len],
        .mode = if (s.treated) s.mode else null,
        .stretch = copies * @as(f32, @floatFromInt(source.len)) / n,
        .loud = loud,
        .lift = std.math.clamp(s.level / @max(loud, 1e-6), 1, 8),
        .strength = both(s.strength),
    };
    // Where two waves do not meet, the step is spread over a few frames. What the change
    // was before the first frame is guessed from where it goes.
    const one = work.change(0);
    const two = if (long > 1) work.change(1) else one;
    const by_change = s.off - (one * both(2) - two);
    // The same guess from what is heard. The smaller step of the two is the one that is new.
    const x0 = work.own[0];
    const x1 = work.own[@min(1, long - 1)];
    const by_sound = s.end - ((x0 + one) * both(2) - (x1 + two));
    const mend = @select(f32, @abs(by_change) <= @abs(by_sound), by_change, by_sound);
    var last = both(0);
    for (work.own, 0..) |x, i| {
        const left = 1 - @as(f32, @floatFromInt(i)) / seam;
        last = work.change(i) + if (left > 0) mend * both(left * left) else both(0);
        s.out[(s.from + i) & s.mask] = x + last;
    }
    s.off = last;
    s.end = work.own[long - 1] + last;
    if (first or s.mode != .hold) return;
    // The next one may take the place of this one, but not of the one that is held.
    if ((s.newest + 1) % kept == s.held) s.newest = (s.newest + kept - 1) % kept;
}
const Work = struct {
    own: []const Pair,
    source: []const Pair,
    /// None, if this wave stays as it is.
    mode: ?Mode,
    stretch: f32,
    loud: f32,
    lift: f32,
    strength: Pair,

    /// How far a frame of the wave is moved.
    fn change(w: *const Work, i: usize) Pair {
        const mode = w.mode orelse return both(0);
        const x = w.own[i];
        const at: f32 = @floatFromInt(i);
        const turn = std.math.tau * at / @as(f32, @floatFromInt(w.own.len));
        const y = switch (mode) {
            .hold, .scramble => looped(w.source, at * w.stretch),
            .drop => both(0),
            .turn => w.own[w.own.len - 1 - i],
            .sine => both(w.loud * std.math.sqrt2 * @sin(turn)),
            .square => both(w.loud * 1.12 * d.tanh(5 * @sin(turn))),
            .overtones => blk: {
                var all = x;
                for ([_]f32{ 2, 3, 5 }, [_]f32{ 0.8, 0.65, 0.5 }) |k, g| all += looped(w.own, at * k) * both(g);
                break :blk all * both(0.66);
            },
            .even => x * both(w.lift),
        };
        return (y - x) * w.strength;
    }
};
/// A wave that goes round and round.
fn looped(w: []const Pair, at: f32) Pair {
    if (w.len == 0) return both(0);
    // One side may not end where it began. A slope closes the round.
    const end = w[w.len - 1] * both(2) - w[w.len -| 2];
    const lean = (end - w[0]) / both(@floatFromInt(w.len));
    const whole: usize = @intFromFloat(at);
    const i = whole % w.len;
    const part = at - @floor(at);
    const a = w[i];
    const b = if (i + 1 < w.len) w[i + 1] else end;
    return a + (b - a) * both(part) - lean * both(@as(f32, @floatFromInt(i)) + part);
}
pub fn tick(s: *Garnet, x: Pair, _: Pair, cv: f32) Pair {
    s.push = cv;
    // Not quite the middle, so that two sides that cancel are also cut.
    const lead = 0.6 * x[0] + 0.4 * x[1];
    const long = s.now - s.from;
    if (long >= s.longest or (long >= s.shortest and s.before <= 0 and lead > 0)) {
        s.close();
        s.from = s.now;
    }
    s.before = lead;
    s.past[s.now & s.mask] = x;
    const y = s.out[(s.now - s.longest - 1) & s.mask];
    s.now += 1;
    return y * both(s.gain);
}
pub fn dry(s: *const Garnet, _: Pair) Pair {
    return s.past[(s.now - s.longest - 2) & s.mask];
}
