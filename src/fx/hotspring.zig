//! Hot Spring: a tank of four springs, two for each side. In a spring the low
//! notes travel faster than the high ones, so a click comes back as a chirp that
//! rises. Each echo passes a row of stretched all-passes, which hold a note back
//! the longer the nearer it is to the frequency above which a spring carries
//! little, after Välimäki, Parker and Abel ("Parametric spring reverberation
//! effect", J. Audio Eng. Soc. 58, 2010). A CV pulse kicks the tank.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Spring = @This();

const V = @Vector(4, f32);
fn all(x: f32) V {
    return @splat(x);
}
/// The all-passes in each spring.
const stages = 100;
/// The longest stretch of one of them, in frames.
const longest = 64;

const Tank = struct {
    name: []const u8,
    /// Milliseconds from one end of each spring and back.
    round: V,
    /// How strongly each bends the chirp.
    bend: V,
    /// How much of the chirp is heard beside the plain echo, and how rough the
    /// transducers are.
    drive: f32,
};
pub const tanks = [_]Tank{
    .{ .name = "Guitar", .round = .{ 33, 37, 41, 45 }, .bend = .{ 0.62, 0.63, 0.60, 0.61 }, .drive = 1.4 },
    .{ .name = "Studio", .round = .{ 56, 61, 67, 73 }, .bend = .{ 0.55, 0.57, 0.54, 0.56 }, .drive = 1 },
    .{ .name = "Dub", .round = .{ 66, 74, 82, 93 }, .bend = .{ 0.70, 0.72, 0.68, 0.71 }, .drive = 2.2 },
    .{ .name = "Broken", .round = .{ 29, 47, 71, 101 }, .bend = .{ 0.75, 0.35, 0.68, 0.52 }, .drive = 3 },
};
const tank_names = blk: {
    var a: [tanks.len][]const u8 = undefined;
    for (&a, tanks) |*x, t| x.* = t.name;
    break :blk a;
};

pub const info = Info{ .name = "Hot Spring", .what = "Spring tank", .words = "reverb spring dub guitar chirp", .cv = "Kick", .whole = true, .mix = 30, .params = &.{
    d.choice("TANK", &tank_names, 1),
    d.fine("DECAY S", 3, 120, 25),
    d.knob("TENSION", 50),
    d.knob("DRIVE", 20),
    d.curved("TONE HZ", 800, 8000, 4200),
    d.curved("LOW CUT", 20, 600, 120),
    d.knob("WOBBLE", 20),
    d.range("PRE MS", 0, 150, 0),
    d.knob("KICK", 50),
    d.range("WIDTH", 0, 200, 100),
} };

rate: f32,
/// What the springs carry.
lines: []V,
head: usize = 0,
/// The insides of the all-passes: `longest` frames of each, one after another.
chain: []V,
step: usize = 0,
/// The stretch of the all-passes in frames.
stretch: usize = 5,
tank: usize = 1,
frames: V = @splat(2000),
goals: V = @splat(2000),
bend: V = @splat(0.6),
back: V = @splat(0),
cut: V = @splat(0),
first: V = @splat(0),
second: V = @splat(0),
drive: f32 = 1,
wobble: f32 = 0,
drift: V = @splat(0),
slow: V = @splat(0),
noise: d.Noise = .{},
late: f32 = 0,
width: f32 = 1,
hit: f32 = 0,
struck: bool = false,
/// How much of the kick is left, and how fast it goes.
kick: f32 = 0,
fade: f32 = 0,
thud: f32 = 0,
before: d.Line,
low: d.Svf = .{},
low_setup: d.Svf.Setup = .{},
steady: d.Svf = .{},
steady_setup: d.Svf.Setup = .{},

pub fn init(alloc: std.mem.Allocator, rate: f32) !Spring {
    const lines = try alloc.alloc(V, try std.math.ceilPowerOfTwo(usize, @intFromFloat(rate * 0.13)));
    errdefer alloc.free(lines);
    @memset(lines, all(0));
    const chain = try alloc.alloc(V, stages * longest);
    errdefer alloc.free(chain);
    @memset(chain, all(0));
    return .{ .rate = rate, .lines = lines, .chain = chain, .before = try .init(alloc, rate * 0.16) };
}
pub fn deinit(s: *Spring, alloc: std.mem.Allocator) void {
    alloc.free(s.lines);
    alloc.free(s.chain);
    s.before.deinit(alloc);
}
pub fn begin(s: *Spring, p: Reader(info.params), c: *const Clock) void {
    s.tank = p.pick("TANK");
    const t = &tanks[s.tank];
    const tension = p.part("TENSION");
    // A tighter spring carries higher and comes back sooner.
    const corner = 2500 + 3000 * tension;
    const stretch: usize = @intFromFloat(std.math.clamp(@round(c.rate / (2 * corner)), 1, longest - 1));
    if (stretch != s.stretch) {
        s.stretch = stretch;
        s.step = 0;
        @memset(s.chain, all(0));
    }
    s.bend = t.bend;
    const round = t.round * all((1.15 - 0.3 * tension) * c.rate / 1000);
    // The all-passes take their time too, this much at 1 kHz.
    const angle = std.math.tau * 1000 * @as(f32, @floatFromInt(stretch)) / c.rate;
    const slowed = all(@floatFromInt(stages * stretch)) * (all(1) - s.bend * s.bend) / (all(1) + s.bend * s.bend + s.bend * all(2 * @cos(angle)));
    s.goals = @max(all(8), round - slowed);
    if (s.frames[0] == 2000) s.frames = s.goals;
    const seconds = p.get("DECAY S");
    s.back = @min(all(0.985), @exp((s.goals + slowed) * all(-3 * std.math.ln10 / (seconds * c.rate))));
    s.cut = all(d.corner(@min(p.get("TONE HZ"), corner), c.rate));
    s.drive = t.drive * (1 + 6 * p.part("DRIVE") * p.part("DRIVE"));
    s.wobble = p.part("WOBBLE") * 0.0006 * c.rate;
    s.late = p.get("PRE MS") * c.rate / 1000;
    s.width = p.part("WIDTH");
    s.hit = p.part("KICK");
    s.fade = @exp(-1 / (0.012 * c.rate));
    s.low_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    s.steady_setup = .init(.high, 30, std.math.sqrt1_2, 0, c.rate);
}
pub fn tick(s: *Spring, in: Pair, _: Pair, cv: f32) Pair {
    const pulse = cv >= 0.5;
    if (pulse and !s.struck) s.kick = s.hit * 2;
    s.struck = pulse;
    s.before.push(s.low.tick(&s.low_setup, in));
    var x = s.before.read(s.late);
    // The transducer gives way when it is driven hard.
    x = d.tanh(x * both(s.drive)) / both(@sqrt(s.drive));
    var driven = V{ x[0], x[0], x[1], x[1] };
    if (s.kick > 0.0001) {
        // A blow against the case: a thump and a rattle.
        s.thud += (s.noise.next() - s.thud) * 0.2;
        driven += V{ 1, -0.8, 0.9, -0.7 } * all(s.kick * s.thud);
        s.kick *= s.fade;
    }
    s.frames += (s.goals - s.frames) * all(0.0005);
    var far = s.frames;
    if (s.wobble > 0) {
        const rattle = V{ s.noise.next(), s.noise.next(), s.noise.next(), s.noise.next() };
        s.slow += (rattle - s.slow) * all(0.0006);
        s.drift += (s.slow - s.drift) * all(0.0006);
        far += @min(all(1), @max(all(-1), s.drift * all(90))) * all(s.wobble);
    }
    const mask = s.lines.len - 1;
    var y: V = undefined;
    inline for (0..4) |i| {
        const at = std.math.clamp(far[i], 2, @as(f32, @floatFromInt(mask - 2)));
        const whole: usize = @intFromFloat(at);
        const a = s.lines[(s.head -% whole) & mask][i];
        const b = s.lines[(s.head -% whole -% 1) & mask][i];
        y[i] = a + (b - a) * (at - @floor(at));
    }
    // The row of all-passes, each `stretch` frames long.
    const cells = s.chain[s.step * stages ..][0..stages];
    for (cells) |*cell| {
        const old = cell.*;
        const w = y - s.bend * old;
        y = s.bend * w + old;
        cell.* = w;
    }
    s.step = if (s.step + 1 >= s.stretch) 0 else s.step + 1;
    // A spring carries little above the frequency where the chirps end.
    s.first += (y - s.first) * s.cut;
    s.second += (s.first - s.second) * s.cut;
    // The far end turns the wave over.
    s.lines[s.head] = driven - s.second * s.back;
    s.head = (s.head + 1) & mask;
    const o = s.second;
    const out = Pair{ o[0] + o[1] * 0.8, o[2] + o[3] * 0.8 } * both(1.1);
    return d.widen(s.steady.tick(&s.steady_setup, out), s.width);
}
