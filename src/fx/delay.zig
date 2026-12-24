//! A delay with a time of its own for each side, and the sound of four kinds
//! of machine.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Delay = @This();
const tau = std.math.tau;

const Kind = enum { clean, tape, bucket, sampler };
/// All-passes that turn an echo into a cloud, in milliseconds.
const blurs = [4]Pair{ .{ 7.3, 8.1 }, .{ 11.9, 10.7 }, .{ 17.7, 19.1 }, .{ 27.1, 25.3 } };

line: d.Line,
blur: [blurs.len]d.Line,
kind: Kind = .tape,
rate: f32,
goal: Pair = both(1),
/// Where the heads stand. A clean delay fades from one place to the next, a
/// tape rolls there and bends the pitch.
time: Pair = both(-1),
next: Pair = both(1),
fade: f32 = 1,
glide: f32 = 1,
feedback: f32 = 0,
cross: f32 = 0,
soft: f32 = 0,
hold: bool = false,
open: f32 = 1,
reverse: bool = false,
turned: Pair = both(0),
low: d.Svf = .{},
high: d.Svf = .{},
machine: [2]d.Svf = @splat(.{}),
setups: [3]d.Svf.Setup = @splat(.{}),
drive: f32 = 1,
phase: f32 = 0,
step: f32 = 0,
depth: f32 = 0,
flutter: f32 = 0,
noise: d.Noise = .{},
drift: [2]f32 = @splat(0),
slow: f32 = 0,
clock: f32 = 0,
beat: f32 = 0,
held: Pair = both(0),
duck: f32 = 0,
env: f32 = 0,
rates: [2]f32 = @splat(1),
width: f32 = 1,

pub const info = Info{ .name = "Twin delay", .words = "echo tape bucket sampler stereo", .cv = "Time", .mix = 35, .params = &.{
    d.choice("MACHINE", &.{ "Clean", "Tape", "Bucket", "Sampler" }, 1),
    d.choice("SYNC L", &d.sync_names, 8),
    d.curved("MS L", 1, 4000, 375),
    d.choice("RIGHT", &.{ "Same as L", "Own time" }, 1),
    d.choice("SYNC R", &d.sync_names, 6),
    d.curved("MS R", 1, 4000, 250),
    d.range("FEEDBACK", 0, 110, 45),
    d.knob("CROSS", 20),
    d.knob("DIFFUSE", 0),
    d.toggle("REVERSE", false),
    d.toggle("HOLD", false),
    d.curved("LOW CUT", 20, 5000, 100),
    d.curved("HIGH CUT", 200, 20000, 9000),
    d.knob("DRIVE", 20),
    d.Param{ .name = "MOD HZ", .min = 1, .max = 2000, .initial = 40, .log = true, .digits = 2 },
    d.knob("MOD", 6),
    d.knob("WEAR", 20),
    d.knob("DUCK", 0),
    d.range("WIDTH", 0, 200, 100),
} };
pub fn init(alloc: std.mem.Allocator, rate: f32) !Delay {
    var s = Delay{ .line = try .init(alloc, rate * 8.2), .blur = undefined, .rate = rate };
    errdefer s.line.deinit(alloc);
    var made: usize = 0;
    errdefer for (s.blur[0..made]) |*l| l.deinit(alloc);
    for (&s.blur, blurs) |*l, ms| {
        l.* = try .init(alloc, @reduce(.Max, ms) * rate / 1000 + 2);
        made += 1;
    }
    return s;
}
pub fn deinit(s: *Delay, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
    for (&s.blur) |*l| l.deinit(alloc);
}
pub fn begin(s: *Delay, p: Reader(info.params), c: *const Clock) void {
    s.kind = @fromBackingInt(@intCast(p.pick("MACHINE")));
    var times: [2]f32 = undefined;
    const syncs = [2]usize{ p.pick("SYNC L"), p.pick("SYNC R") };
    const free = [2]f32{ p.get("MS L"), p.get("MS R") };
    for (&times, syncs, free) |*t, sync, ms| {
        t.* = c.rate * if (sync == 0) ms / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
        // Four seconds fit, twice over for the way back.
        while (t.* > c.rate * 4) t.* /= 2;
    }
    if (!p.on("RIGHT")) times[1] = times[0];
    s.goal = times;
    if (s.time[0] < 0) {
        s.time = s.goal;
        s.next = s.goal;
    }
    s.glide = d.reach(if (s.kind == .bucket) 30 else 120, c.rate);
    s.hold = p.on("HOLD");
    s.feedback = p.part("FEEDBACK");
    s.cross = p.part("CROSS");
    s.soft = p.part("DIFFUSE") * 0.68;
    s.reverse = p.on("REVERSE");
    const wear = p.part("WEAR");
    // The slower a bucket brigade is clocked, the duller it gets.
    const longest = @reduce(.Max, s.goal) / c.rate;
    const top: f32 = switch (s.kind) {
        .clean => 20000,
        .tape => 15000 - 9000 * wear,
        .bucket => std.math.clamp(4096 / (2 * longest) * 0.45 * (1.2 - 0.8 * wear), 900, 14000),
        .sampler => 14000 - 9000 * wear,
    };
    s.setups = .{
        .init(.high, p.get("LOW CUT"), 0.6, 0, c.rate),
        if (d.open(p.get("HIGH CUT"))) .{} else .init(.low, p.get("HIGH CUT"), 0.6, 0, c.rate),
        if (s.kind == .clean) .{} else .init(.low, top, std.math.sqrt1_2, 0, c.rate),
    };
    s.drive = 1 + 5 * p.part("DRIVE");
    s.step = p.get("MOD HZ") / c.rate;
    const depth = p.part("MOD");
    s.depth = depth * depth * 0.008 * c.rate;
    s.flutter = if (s.kind == .tape) wear * 0.0035 * c.rate else 0;
    s.slow = d.corner(3, c.rate);
    // Half the rate of the sampler's ancestors at full wear.
    s.clock = @min(1, (32000 - 20000 * wear) / c.rate);
    s.duck = p.part("DUCK");
    s.rates = .{ d.reach(4, c.rate), d.reach(180, c.rate) };
    s.width = p.part("WIDTH");
}
/// One head. Backwards, two of them take turns, each a piece as long as the
/// delay, and one fades in where the other fades out.
fn read(s: *const Delay, time: Pair, move: Pair) Pair {
    if (!s.reverse) return s.line.apart(@max(both(1), time - both(1) + move));
    const other = s.turned + both(0.5);
    const second = other - @floor(other);
    const share = both(0.5) - both(0.5) * @cos(s.turned * both(tau));
    return s.line.apart(@max(both(1), s.turned * time * both(2) + move)) * share + s.line.apart(@max(both(1), second * time * both(2) + move)) * (both(1) - share);
}
pub fn tick(s: *Delay, in: Pair, _: Pair, cv: f32) Pair {
    const goal = @min(both(s.rate * 4), s.goal * both(if (cv == 0) 1 else @exp2(cv * 2)));
    var move = both(0);
    s.phase += s.step;
    s.phase -= @floor(s.phase);
    s.open += ((if (s.hold) @as(f32, 0) else 1) - s.open) * 0.002;
    if (!s.hold) {
        if (s.depth > 0) move += Pair{ @sin(tau * s.phase), @cos(tau * s.phase) } * both(s.depth);
        if (s.flutter > 0) {
            s.drift[0] += (s.noise.next() - s.drift[0]) * s.slow;
            s.drift[1] += (s.drift[0] - s.drift[1]) * s.slow;
            move += both(std.math.clamp(s.drift[1] / @sqrt(s.slow) * 1.6, -1, 1) * s.flutter);
        }
    }
    s.turned += both(1) / @max(both(1), s.time * both(if (s.reverse) 1 else 2));
    s.turned -= @floor(s.turned);
    var y: Pair = undefined;
    if (s.kind == .tape or s.kind == .bucket) {
        s.time += (goal - s.time) * both(s.glide);
        s.next = s.time;
        y = s.read(s.time, move);
    } else {
        if (s.fade >= 1) {
            s.time = s.next;
            if (@reduce(.Max, @abs(goal - s.time)) > 0.5) {
                s.next = goal;
                s.fade = 0;
            }
        }
        if (s.fade < 1) {
            s.fade = @min(1, s.fade + 1 / (0.04 * s.rate));
            y = s.read(s.time, move) * both(1 - s.fade) + s.read(s.next, move) * both(s.fade);
        } else y = s.read(s.time, move);
    }
    if (s.hold) {
        // What goes round stays as it is.
        s.line.push(s.line.tap(@as(usize, @intFromFloat(@max(1, @round(s.time[0])))) - 1) * Pair{ 1, 0 } + s.line.tap(@as(usize, @intFromFloat(@max(1, @round(s.time[1])))) - 1) * Pair{ 0, 1 } + in * both(s.open));
    } else {
        if (s.soft > 0) for (&s.blur, blurs) |*l, ms| {
            const old = l.apart(ms * both(s.rate / 1000));
            const new = y - old * both(s.soft);
            l.push(new);
            y = old + new * both(s.soft);
        };
        y = s.machine[1].tick(&s.setups[2], s.machine[0].tick(&s.setups[2], y));
        if (s.kind == .sampler) {
            // Holds every sample a little, in twelve bits.
            s.beat += s.clock;
            if (s.beat >= 1) {
                s.beat -= 1;
                s.held = @round(d.limit(y, 1.5) * both(2048)) / both(2048);
            }
            y = s.held;
        }
        const drive = both(s.drive);
        // A bucket leans to one side, which adds the even overtones.
        const lean = both(if (s.kind == .bucket) 0.12 * (s.drive - 1) else 0);
        const back = s.high.tick(&s.setups[1], s.low.tick(&s.setups[0], y));
        const warm = (d.tanh(back * drive + lean) - d.tanh(lean)) / drive;
        const mixed = warm * both(1 - s.cross) + d.swap(warm) * both(s.cross);
        s.line.push(in * both(s.open) + mixed * both(s.feedback));
    }
    const level = @min(1, d.loudest(in));
    s.env += (level - s.env) * s.rates[if (level > s.env) 0 else 1];
    return d.widen(y, s.width) * both(1 / (1 + s.duck * s.env * 12));
}
