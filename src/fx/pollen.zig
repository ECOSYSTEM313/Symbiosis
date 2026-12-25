//! Pollen: a grain echo. What comes in is written down, and short pieces
//! of it are played again, each from a moment, at a pitch and on a side of its
//! own. FLOCK has them follow a leader that wanders, as starlings do, and
//! FREEZE holds what was heard so that the grains go on over it.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Reader = d.Reader;
const Clock = d.Clock;
const Pollen = @This();

pub const most = 64;
/// Seconds that are kept.
pub const memory = 8;
/// How near the writing a grain fades, so that it never jumps across.
const edge = 64;

pub const Window = enum { hann, gauss, tukey, pluck, swell };
/// The half steps in an octave that a scattered pitch may land on.
pub const chords = [_][]const u4{ &.{}, &.{0}, &.{ 0, 7 }, &.{ 0, 4, 7 }, &.{ 0, 3, 7 }, &.{ 0, 5, 7 }, &.{ 0, 3, 7, 10 }, &.{ 0, 2, 4, 6, 8, 10 } };

const Grain = struct {
    age: u32 = 0,
    /// Nothing for one that is over.
    length: u32 = 0,
    at: f64 = 0,
    rate: f64 = 1,
    /// What the rate is multiplied by each frame.
    bend: f64 = 1,
    gain: Pair = @splat(0),
};

ring: []Pair,
head: usize = 0,
grains: [most]Grain = @splat(.{}),
noise: d.Noise = .{},
/// Frames until the next grain.
due: f32 = 0,
/// Where the leader of the flock is: when, to which side and at what pitch.
lead: [3]f32 = @splat(0),
breath: f32 = 0,
back: Pair = @splat(0),
low: Pair = @splat(0),
high: Pair = @splat(0),

rate: f32 = 48000,
time: f32 = 0,
spray: f32 = 0,
size: f32 = 0,
interval: f32 = 0,
even: bool = false,
flock: f32 = 0,
pitch: f32 = 0,
chord: usize = 1,
scatter: f32 = 0,
glide: f32 = 0,
reverse: f32 = 0,
window: Window = .hann,
feedback: f32 = 0,
tone: f32 = 1,
width: f32 = 1,
level: f32 = 1,
frozen: bool = false,

pub const info = Info{ .name = "Pollen", .what = "Grain echo", .words = "granular delay cloud freeze texture swarm flock stutter shimmer particle", .cv = "Time", .mix = 40, .params = &.{
    d.choice("SYNC", &d.sync_names, 0),
    d.curved("TIME MS", 1, 4000, 450),
    d.knob("SPRAY", 30),
    d.curved("SIZE MS", 10, 1000, 160),
    d.curved("DENSITY", 1, 200, 18),
    d.choice("TIMING", &.{ "Random", "Even" }, 0),
    d.knob("FLOCK", 40),
    d.range("PITCH", -24, 24, 0),
    d.choice("CHORD", &.{ "Free", "Octaves", "Fifths", "Major", "Minor", "Sus", "Seventh", "Whole" }, 1),
    d.knob("SCATTER", 0),
    d.range("GLIDE", -12, 12, 0),
    d.knob("REVERSE", 0),
    d.choice("WINDOW", &.{ "Hann", "Gauss", "Tukey", "Pluck", "Swell" }, 0),
    d.knob("FEEDBACK", 30),
    d.curved("TONE HZ", 200, 20000, 7000),
    d.knob("WIDTH", 80),
    d.toggle("FREEZE", false),
} };

pub fn init(alloc: std.mem.Allocator, rate: f32) !Pollen {
    const ring = try alloc.alloc(Pair, @as(usize, @intFromFloat(rate * memory)));
    @memset(ring, both(0));
    return .{ .ring = ring, .rate = rate };
}
pub fn deinit(s: *Pollen, alloc: std.mem.Allocator) void {
    alloc.free(s.ring);
}
pub fn begin(s: *Pollen, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
    while (seconds > memory / 2) seconds /= 2;
    s.time = seconds * c.rate;
    const spray = p.part("SPRAY");
    s.spray = spray * spray * 2 * c.rate;
    s.size = p.get("SIZE MS") / 1000 * c.rate;
    const density = p.get("DENSITY");
    s.interval = c.rate / density;
    s.even = p.pick("TIMING") == 1;
    s.flock = p.part("FLOCK");
    s.pitch = @round(p.get("PITCH"));
    s.chord = p.pick("CHORD");
    s.scatter = p.part("SCATTER");
    s.glide = p.get("GLIDE");
    s.reverse = p.part("REVERSE");
    s.window = @fromBackingInt(@intCast(p.pick("WINDOW")));
    s.feedback = p.part("FEEDBACK") * 0.97;
    s.tone = d.corner(p.get("TONE HZ"), c.rate);
    s.width = p.part("WIDTH");
    // So that many grains are no louder than a few.
    s.level = 1 / @sqrt(@max(1, density * s.size / c.rate * 0.5));
    s.frozen = p.on("FREEZE");
    s.breath += @as(f32, @floatFromInt(c.frames)) / c.rate * 0.13;
    s.breath -= @floor(s.breath);
}

/// From 0 up to 1.
fn chance(s: *Pollen) f32 {
    return @min(0.999999, s.noise.next() * 0.5 + 0.5);
}
/// The nearest pitch that the chord allows.
pub fn quantize(semitones: f32, chord: usize) f32 {
    const allowed = chords[@min(chord, chords.len - 1)];
    if (allowed.len == 0) return semitones;
    const octave = @floor(semitones / 12);
    var best: f32 = semitones;
    var distance: f32 = 100;
    for ([_]f32{ -1, 0, 1 }) |k| for (allowed) |step| {
        const note = (octave + k) * 12 + @as(f32, @floatFromInt(step));
        if (@abs(note - semitones) < distance) {
            distance = @abs(note - semitones);
            best = note;
        }
    };
    return best;
}

fn spawn(s: *Pollen, time: f32) void {
    // The leader takes a small step, and the flock goes with it as far as FLOCK says.
    for (&s.lead, [_]f32{ 0, -1, -1 }) |*at, lowest| at.* = std.math.clamp(at.* + s.noise.next() * 0.12, lowest, 1);
    const own = [3]f32{ s.chance(), s.noise.next(), s.noise.next() };
    var mine: [3]f32 = undefined;
    for (&mine, own, s.lead) |*to, a, b| to.* = a + (b - a) * s.flock;
    const flip = s.chance() < s.reverse;
    const stretch = 1 + s.noise.next() * 0.2;
    const slot = for (&s.grains) |*g| {
        if (g.length == 0) break g;
    } else return;
    const semitones = s.pitch + quantize(mine[2] * s.scatter * 24, s.chord);
    const rate: f64 = std.math.pow(f64, 2, semitones / 12.0);
    const end = rate * std.math.pow(f64, 2, s.glide / 12.0);
    const fast = @max(rate, end);
    const moving: f64 = if (s.frozen) 0 else 1;
    const cap: f64 = @floatFromInt(s.ring.len);
    var length: f64 = @max(16, s.size * stretch);
    // How near and how far a grain may start without meeting the writing.
    var near: f64 = undefined;
    var far: f64 = undefined;
    while (true) : (length *= 0.5) {
        if (length < 16) return;
        near = if (flip) edge else edge + @max(0, fast - moving) * length;
        far = cap - edge - length * if (flip) moving + fast else @max(0, moving - @min(rate, end));
        if (near <= far) break;
    }
    const delay = std.math.clamp(@as(f64, time + mine[0] * s.spray), near, far);
    var at = @as(f64, @floatFromInt(s.head)) - delay;
    if (at < 0) at += cap;
    const side = std.math.clamp(mine[1] * s.width, -1, 1);
    slot.* = .{
        .length = @intFromFloat(length),
        .at = at,
        .rate = if (flip) -rate else rate,
        .bend = std.math.pow(f64, end / rate, 1 / length),
        .gain = Pair{ @sqrt(1 - side), @sqrt(1 + side) } * both(s.level),
    };
}

fn shade(w: Window, u: f32) f32 {
    return switch (w) {
        .hann => 0.5 - 0.5 * @cos(std.math.tau * u),
        .gauss => blk: {
            const x = (u - 0.5) * 5.5;
            break :blk @max(0, (@exp(-0.5 * x * x) - 0.022794) / (1 - 0.022794));
        },
        .tukey => blk: {
            const near = @min(u, 1 - u);
            break :blk if (near < 0.2) 0.5 - 0.5 * @cos(std.math.pi * near / 0.2) else 1;
        },
        .pluck => @min(1, u * 40) * (1 - u) * (1 - u) * (1 - u),
        .swell => u * u * @min(1, (1 - u) * 20),
    };
}

fn read(s: *const Pollen, at: f64) Pair {
    const n: usize = @intFromFloat(at);
    const t = both(@floatCast(at - @floor(at)));
    const len = s.ring.len;
    const x0 = s.ring[(n + len - 1) % len];
    const x1 = s.ring[n % len];
    const x2 = s.ring[(n + 1) % len];
    const x3 = s.ring[(n + 2) % len];
    const a = x0 * both(-0.5) + x1 * both(1.5) - x2 * both(1.5) + x3 * both(0.5);
    const b = x0 - x1 * both(2.5) + x2 * both(2) - x3 * both(0.5);
    return ((a * t + b) * t + (x2 - x0) * both(0.5)) * t + x1;
}

pub fn tick(s: *Pollen, x: Pair, _: Pair, cv: f32) Pair {
    if (!s.frozen) {
        s.ring[s.head] = x + s.back;
        s.head += 1;
        if (s.head == s.ring.len) s.head = 0;
    }
    s.due -= 1;
    if (s.due <= 0) {
        const time = if (cv == 0) s.time else std.math.clamp(s.time * @exp2(cv * 2), 0, s.rate * memory / 2);
        s.spawn(time);
        // By chance the gaps are as uneven as rain, and the flock comes in waves.
        const gap = if (s.even) 1 else @min(4, -@log(@max(1e-6, s.chance())));
        const wave = 1 + s.flock * 0.8 * @sin(std.math.tau * s.breath);
        s.due += @max(1, s.interval * gap * wave);
        s.due = @max(0, s.due);
    }
    var out = both(0);
    const cap: f64 = @floatFromInt(s.ring.len);
    const head: f64 = @floatFromInt(s.head);
    for (&s.grains) |*g| {
        if (g.length == 0) continue;
        var behind = head - g.at;
        if (behind < 0) behind += cap;
        const clear: f32 = @floatCast(@min(1, @min(behind, cap - behind) / edge));
        const u = @as(f32, @floatFromInt(g.age)) / @as(f32, @floatFromInt(g.length));
        out += s.read(g.at) * g.gain * both(shade(s.window, u) * clear);
        g.at += g.rate;
        g.rate *= g.bend;
        if (g.at >= cap) g.at -= cap;
        if (g.at < 0) g.at += cap;
        g.age += 1;
        if (g.age >= g.length) g.length = 0;
    }
    // What goes round loses its top and its rumble, and cannot pass full level.
    s.low += (out - s.low) * both(s.tone);
    s.high += (s.low - s.high) * both(d.corner(30, s.rate));
    s.back = d.tanh(s.low - s.high) * both(s.feedback);
    return out;
}
