//! Foghorn: a voice from far away, over a wire, over the air or out of a horn. Each of
//! its machines has the band that it lets through, an amplifier that is too small, what it
//! does to the numbers or the tape, and its own noise, which is only there while somebody
//! speaks. The codec of the telephone is the real one, 8000 numbers a second with 8 bits
//! on a curve; the other numbers are chosen.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Foghorn = @This();
const flat = std.math.sqrt1_2;
const tau = std.math.tau;

pub const Model = enum {
    telephone,
    old_phone,
    walkie,
    megaphone,
    radio,
    station,
    answering,
    toy,
    pub const names = [_][]const u8{ "Telephone", "Old phone", "Walkie-talkie", "Megaphone", "AM radio", "Station", "Answer tape", "Toy robot" };
    const Make = struct {
        low: f32,
        high: f32,
        bell: f32,
        db: f32,
        circuit: studio.Circuit,
        push: f32,
        /// How often it takes a number, and how many bits that has. 0 are eight on a curve.
        rate: f32 = 0,
        bits: f32 = 0,
        squeeze: f32 = 0.5,
        hiss: f32 = 0,
        crackle: f32 = 0,
        hum: f32 = 0,
        whistle: f32 = 0,
        /// The burst when somebody lets go of the button.
        tail: f32 = 0,
        /// Seconds between the echoes of its place.
        far: f32 = 0.06,
        wow: f32 = 0,
        /// In decibels, so that all are about as loud.
        trim: f32 = 0,
    };
    fn make(m: Model) Make {
        return switch (m) {
            .telephone => .{ .low = 300, .high = 3400, .bell = 1800, .db = 2, .circuit = .opamp, .push = 0, .rate = 8000, .hiss = 0.4, .squeeze = 0.4 },
            .old_phone => .{ .low = 420, .high = 2700, .bell = 1400, .db = 8, .circuit = .germanium, .push = 12, .hiss = 0.4, .crackle = 1, .hum = 0.3, .trim = -8 },
            .walkie => .{ .low = 380, .high = 3000, .bell = 1700, .db = 5, .circuit = .class_ab, .push = 16, .hiss = 1, .crackle = 0.4, .tail = 1, .squeeze = 0.9, .trim = -8 },
            .megaphone => .{ .low = 480, .high = 4600, .bell = 1500, .db = 11, .circuit = .class_ab, .push = 14, .hiss = 0.3, .far = 0.031, .trim = -10 },
            .radio => .{ .low = 110, .high = 4300, .bell = 900, .db = 2, .circuit = .pentode, .push = 6, .hiss = 0.7, .crackle = 0.3, .hum = 0.5, .whistle = 0.6, .squeeze = 0.8, .wow = 0.2, .trim = -5 },
            .station => .{ .low = 260, .high = 4000, .bell = 1100, .db = 7, .circuit = .opamp, .push = 6, .hum = 0.3, .far = 0.093, .trim = -7 },
            .answering => .{ .low = 220, .high = 3100, .bell = 1200, .db = 4, .circuit = .jfet, .push = 8, .hiss = 0.9, .wow = 1, .squeeze = 0.8, .trim = -7 },
            .toy => .{ .low = 500, .high = 5200, .bell = 2600, .db = 9, .circuit = .discrete, .push = 6, .rate = 6500, .bits = 4, .hiss = 0.1, .trim = -4 },
        };
    }
};
pub const info = Info{
    .name = "Foghorn",
    .what = "Voice from afar",
    .words = "telephone phone radio megaphone walkie talkie bullhorn lofi lo-fi speaker intercom answering machine voice vocal am codec robot station announcement",
    .cv = "Tone",
    .mix = 100,
    .params = &.{
        d.choice("MODEL", &Model.names, 0),
        d.range("DRIVE DB", 0, 36, 6),
        d.range("TONE", -100, 100, 0),
        d.knob("CODEC", 100),
        d.knob("SQUEEZE", 60),
        d.knob("NOISE", 30),
        d.knob("GATE", 25),
        d.knob("WOBBLE", 30),
        d.knob("SPACE", 0),
        d.tenths("OUT DB", -240, 240, 0),
    },
};
curves: *const [studio.Circuit.count]studio.Curve,
rate: f32,
is: ?Model = null,
make: Model.Make = undefined,
/// How far the band is moved, in octaves, and how far the knob has it.
tone: f32 = 1000,
wish: f32 = 0,
low: [2]d.Svf = @splat(.{}),
low_setup: d.Svf.Setup = .{},
high: [4]d.Svf = @splat(.{}),
high_setup: d.Svf.Setup = .{},
bell: d.Svf = .{},
bell_setup: d.Svf.Setup = .{},
twice: d.Twice = .{},
stage: studio.Stage,
level: f32 = 0,
near: f32 = 0,
short: f32,
up: f32,
down: f32,
/// How far the gate is open, and how long it has been shut, in seconds.
open: f32 = 0,
shut: f32 = 10,
quick: f32,
taken: f32 = 0,
held: f32 = 0,
moved: d.Line,
turn: [3]f32 = @splat(0),
place: d.Line,
back: f32 = 0,
noise: d.Noise = .{},
spark: f32 = 0,
push: f32 = 1,
codec: f32 = 1,
squeeze: f32 = 0,
loud: f32 = 0,
gate: f32 = 0,
wobble: f32 = 0,
space: f32 = 0,
gain: f32 = 1,
dry_past: [d.Twice.delay]Pair = @splat(both(0)),
dry_at: usize = 0,
dry_now: Pair = both(0),
/// Where the tape runs at rest, in frames.
const tape_ms = 4;

pub fn init(alloc: std.mem.Allocator, rate: f32) !Foghorn {
    const curves = studio.curves();
    var moved = try d.Line.init(alloc, 0.01 * rate);
    errdefer moved.deinit(alloc);
    return .{ .curves = curves, .rate = rate, .stage = .{ .curve = &curves[0] }, .moved = moved, .place = try .init(alloc, 0.4 * rate), .up = d.reach(4, rate), .short = d.reach(45, rate), .down = d.reach(140, rate), .quick = d.reach(4, rate) };
}
pub fn deinit(s: *Foghorn, alloc: std.mem.Allocator) void {
    s.moved.deinit(alloc);
    s.place.deinit(alloc);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
pub fn dry(s: *const Foghorn, _: Pair) Pair {
    return s.dry_now;
}
pub fn begin(s: *Foghorn, p: Reader(info.params), c: *const Clock) void {
    const model: Model = @fromBackingInt(@intCast(p.pick("MODEL")));
    if (s.is != model) {
        s.is = model;
        s.make = model.make();
        s.stage = .{ .curve = &s.curves[@backingInt(s.make.circuit)] };
        s.stage.set(s.make.circuit, 0, 2 * s.rate);
        s.tone = 1000;
    }
    s.wish = p.part("TONE");
    if (!c.driven) s.set(s.wish);
    s.push = d.linear(p.get("DRIVE DB") + s.make.push) * 1.4;
    s.codec = p.part("CODEC");
    s.squeeze = @min(1, p.part("SQUEEZE") * 2 * s.make.squeeze);
    s.loud = p.part("NOISE") * p.part("NOISE") * 0.12;
    s.gate = d.linear(-66 + 40 * p.part("GATE"));
    s.wobble = p.part("WOBBLE") * s.make.wow;
    s.space = p.part("SPACE");
    s.gain = d.linear(p.get("OUT DB") + s.make.trim);
}
/// Moves the band by up to an octave.
fn set(s: *Foghorn, tone: f32) void {
    if (@abs(tone - s.tone) < 0.004) return;
    s.tone = tone;
    const by = @exp2(std.math.clamp(tone, -2, 2));
    s.low_setup = .init(.high, s.make.low * by, flat, 0, s.rate);
    s.high_setup = .init(.low, s.make.high * by, flat, 0, s.rate);
    s.bell_setup = .init(.bell, s.make.bell * by, 1.2, s.make.db, s.rate);
}
fn bend(s: *Foghorn, x: Pair) Pair {
    return s.stage.tick(x * both(s.push));
}
/// What is left of a number after the curve and eight bits.
fn curved(x: f32) f32 {
    const top = @log(256.0);
    const y = @log(1 + 255 * @min(1, @abs(x))) / top;
    const z = (@exp(@round(y * 127) / 127 * top) - 1) / 255;
    return if (x < 0) -z else z;
}
pub fn tick(s: *Foghorn, in: Pair, _: Pair, cv: f32) Pair {
    s.dry_now = s.dry_past[s.dry_at];
    s.dry_past[s.dry_at] = in;
    s.dry_at = (s.dry_at + 1) % d.Twice.delay;
    if (cv != 0 or s.tone == 1000) s.set(s.wish + cv);
    const m = &s.make;
    var x = both(0.5 * (in[0] + in[1]));
    for (&s.low) |*f| x = f.tick(&s.low_setup, x);
    // It turns up what is soft, but not the room behind it.
    const now = @abs(x[0]);
    s.level += (now - s.level) * if (now > s.level) s.up else s.down;
    s.near += (now - s.near) * if (now > s.near) s.up else s.short;
    const heard = s.near > s.gate;
    s.open += (@as(f32, @floatFromInt(@intFromBool(heard))) - s.open) * s.quick;
    s.shut = if (heard) 0 else s.shut + 1 / s.rate;
    x *= both(s.open * std.math.pow(f32, 0.25 / @max(0.02, s.level), s.squeeze));
    x = s.twice.run(x, s, bend) * both(@sqrt(1 + 0.05 * s.push * s.push) / s.push);
    x = s.bell.tick(&s.bell_setup, x);
    for (s.high[0..2]) |*f| x = f.tick(&s.high_setup, x);
    if (m.rate > 0 and s.codec > 0) {
        s.taken += @min(1, m.rate / s.rate);
        if (s.taken >= 1) {
            s.taken -= 1;
            const steps = @exp2(m.bits - 1);
            s.held = if (m.bits == 0) curved(x[0]) else @round(x[0] * steps) / steps;
        }
        x += (both(s.held) - x) * both(s.codec);
    }
    // The noise of the way.
    if (s.loud > 0) {
        const burst = if (s.shut < 0.16) m.tail * 2.5 * @min(1, (0.16 - s.shut) * 40) * @min(1, 0.2 + s.shut * 30) else 0;
        var n = s.noise.next() * (m.hiss * s.open + if (s.open < 0.9) burst else 0);
        if (m.crackle > 0) {
            const luck = s.noise.next();
            if (luck > 1 - 60 * m.crackle / s.rate) s.spark = s.noise.next() * 9;
            n += s.spark * s.open;
            s.spark *= 1 - s.quick * 6 / (1 + 6 * s.quick);
        }
        s.turn[0] += 100 / s.rate;
        s.turn[0] -= @floor(s.turn[0]);
        s.turn[1] += (1150 + 260 * @sin(tau * s.turn[2])) / s.rate;
        s.turn[1] -= @floor(s.turn[1]);
        if (m.hum > 0) n += m.hum * s.open * (2 * @abs(2 * s.turn[0] - 1) - 1);
        if (m.whistle > 0) n += m.whistle * s.open * 0.25 * @sin(tau * s.turn[1]);
        x += both(n * s.loud);
    }
    s.turn[2] += 0.61 / s.rate;
    s.turn[2] -= @floor(s.turn[2]);
    for (s.high[2..]) |*f| x = f.tick(&s.high_setup, x);
    // A tape that does not run evenly.
    s.moved.push(x);
    if (s.wobble > 0) {
        const slow = @sin(tau * s.turn[2]) + 0.4 * @sin(tau * (7 * s.turn[2] + 0.3));
        x = s.moved.smooth((1 + s.wobble * (1 + 0.6 * slow)) * tape_ms * 0.001 * s.rate * 0.8);
    }
    // Other loudspeakers, further away.
    const steps = m.far * s.rate;
    const one = s.place.read(steps);
    const two = s.place.read(steps * 1.83);
    const three = s.place.read(steps * 2.71);
    const echo = Pair{ one[0] * 0.7 + three[0] * 0.45, two[0] * 0.6 + three[0] * 0.3 };
    s.back += (three[0] - s.back) * 0.25;
    s.place.push(x + both(s.back * 0.45));
    x += echo * both(s.space);
    return x * both(s.gain);
}
