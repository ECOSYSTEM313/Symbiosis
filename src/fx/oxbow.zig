//! Time Bender: bends the time of what goes through. It keeps the last seconds and
//! plays them at another speed. **Speed** plays each stretch of the song slower
//! or faster and catches up at the next one, half speed among them. **Backwards**
//! plays the last stretch from its end. **Stop** brakes like a turntable whose
//! motor is off, and **Scratch** puts the needle where the knob or a cable says.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Oxbow = @This();

pub const Mode = enum {
    speed,
    backwards,
    stop,
    scratch,
    pub const names = [_][]const u8{ "Speed", "Backwards", "Stop", "Scratch" };
};
pub const speeds = [_]f32{ 0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75, 1, 1.5, 2, 3, 4 };
const longest = 5.0;

pub const info = d.Info{ .name = "Time Bender", .what = "Time bender", .words = "half time halftime speed reverse tape stop brake vinyl scratch double slow turntable", .cv = "Hold", .whole = true, .mix = 100, .params = &.{
    d.choice("MODE", &Mode.names, 0),              d.choice("SPEED", &.{ "1/4", "1/3", "1/2", "2/3", "3/4", "1x", "3/2", "2x", "3x", "4x" }, 2), d.choice("LENGTH", &d.length_names, 12),
    d.choice("RUN", &.{ "Off", "On", "Jack" }, 1), d.curved("FADE MS", 1, 100, 8),                                                               d.range("BRAKE", -100, 100, 0),
    d.knob("NEEDLE", 0),                           d.curved("KEEP HZ", 20, 500, 20),
} };

/// A place in the past that moves.
const Head = struct { back: f64 = 1, rate: f64 = 1 };

line: d.Line,
heads: [2]Head = @splat(.{}),
now: usize = 0,
/// How far the newer head has come in, and how far what they play has.
blend: f32 = 1,
heard: f32 = 0,
/// Frames since the stretch or the brake began.
since: f64 = 0,
running: bool = false,
mode: Mode = .speed,
speed: f64 = 0.5,
length: f64 = 48000,
beats: f64 = 0,
step: f64 = 0,
span: f64 = 4,
last: i64 = 0,
run: usize = 1,
ramp: f32 = 1,
brake: f64 = 1,
needle: f32 = 0,
put: [2]f32 = @splat(0),
settle: f32 = 1,
keep: d.Svf = .{},
keep_setup: ?d.Svf.Setup = null,
thin: [2]d.Svf = @splat(.{}),
thin_setup: ?d.Svf.Setup = null,
rate: f32,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Oxbow {
    // Backwards at twice the speed, a stretch reaches three times its length back.
    return .{ .line = try .init(alloc, rate * (3 * longest + 0.5)), .rate = rate };
}
pub fn deinit(s: *Oxbow, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Oxbow, p: Reader(info.params), c: *const Clock) void {
    const mode: Mode = @fromBackingInt(@intCast(p.pick("MODE")));
    if (mode != s.mode) s.running = false;
    s.mode = mode;
    s.speed = speeds[p.pick("SPEED")];
    s.span = d.lengths[p.pick("LENGTH")];
    while (s.span * 60 / c.tempo > longest) s.span /= 2;
    s.length = @max(64, s.span * 60 / c.tempo * c.rate);
    s.step = c.tempo / 60 / c.rate;
    if (c.playing) s.beats = c.position;
    s.run = p.pick("RUN");
    s.ramp = 1 / @max(8, p.get("FADE MS") * c.rate / 1000);
    s.brake = @exp2(p.part("BRAKE") * 2);
    s.needle = p.part("NEEDLE");
    s.settle = d.reach(12, c.rate);
    const keep = p.get("KEEP HZ");
    s.keep_setup = if (keep <= 20.5) null else .init(.low, keep, std.math.sqrt1_2, 0, c.rate);
    // Faster than it was played, the highest tones would fold back.
    const fast = if (mode == .speed or mode == .backwards) s.speed else 1;
    s.thin_setup = if (fast <= 1) null else .init(.low, @floatCast(0.4 * c.rate / fast), 0.6, 0, c.rate);
}
/// A new head sets off, and the old one goes on while it fades.
fn launch(s: *Oxbow, back: f64, rate: f64) void {
    s.now ^= 1;
    s.heads[s.now] = .{ .back = back, .rate = rate };
    s.blend = 0;
}
fn enter(s: *Oxbow) void {
    s.since = 0;
    switch (s.mode) {
        .speed => s.launch(if (s.speed > 1) s.length else 1, s.speed),
        .backwards => s.launch(1, -@min(2, s.speed)),
        .stop => s.launch(1, 1),
        .scratch => s.put = @splat(1),
    }
}
pub fn tick(s: *Oxbow, in: Pair, _: Pair, cv: f32) Pair {
    // What is kept goes straight through, and the rest into the past.
    const low = if (s.keep_setup) |*k| s.keep.tick(k, in) else both(0);
    var x = in - low;
    if (s.thin_setup) |*t| x = s.thin[1].tick(t, s.thin[0].tick(t, x));
    s.line.push(x);
    const stretch: i64 = @intFromFloat(@floor(s.beats / s.span + 1e-7));
    s.beats += s.step;
    const on = switch (s.run) {
        0 => false,
        1 => true,
        else => cv >= 0.5,
    };
    const fresh = on and !s.running;
    if (fresh or (on and stretch != s.last and (s.mode == .speed or s.mode == .backwards))) s.enter();
    // Faster, a stretch is over before the next one comes, and plays again.
    if (on and s.mode == .speed and s.speed > 1) {
        const turn = s.length / s.speed;
        if (@mod(s.since, turn) < 1 and s.since >= 1) s.launch(@min(s.line.most() - 1, s.length + s.since), s.speed);
    }
    s.last = stretch;
    s.running = on;
    s.since += 1;
    s.heard = std.math.clamp(s.heard + if (on) s.ramp else -s.ramp, 0, 1);
    s.blend = @min(1, s.blend + s.ramp);
    if (s.heard <= 0) return in;

    var y: Pair = undefined;
    if (s.mode == .scratch) {
        const reach = std.math.clamp(s.needle + if (s.run == 1) cv else 0, 0, 1) * @as(f32, @floatCast(s.length)) + 1;
        s.put[0] += (reach - s.put[0]) * s.settle;
        s.put[1] += (s.put[0] - s.put[1]) * s.settle;
        y = s.line.smooth(s.put[1]);
    } else {
        var level: f32 = 1;
        if (s.mode == .stop) {
            const left = @max(0, 1 - s.since / s.length);
            s.heads[s.now].rate = std.math.pow(f64, left, s.brake);
            // A needle that hardly moves gives hardly anything.
            level = @floatCast(@min(1, s.heads[s.now].rate * 12));
        }
        for (&s.heads) |*h| h.back = std.math.clamp(h.back + 1 - h.rate, 1, s.line.most());
        const angle = s.blend * std.math.pi / 2.0;
        y = s.line.smooth(@floatCast(s.heads[s.now].back)) * both(@sin(angle) * level);
        if (s.blend < 1) y += s.line.smooth(@floatCast(s.heads[s.now ^ 1].back)) * both(@cos(angle) * level);
    }
    return (in - low) * both(1 - s.heard) + y * both(s.heard) + low;
}
