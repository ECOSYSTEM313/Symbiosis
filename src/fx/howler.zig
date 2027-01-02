//! Howler Monkey: a talk box that is put together from parts. A driver plays the sound
//! into a tube, the tube ends in a mouth, and a microphone stands in front of it. Each of
//! the parts can come from another box.
//!
//! The mouth is a row of twelve short pipes, each with its own width, as in a real one. It
//! is given its shape by a voice at the side jack, whose resonances are worked out two
//! hundred times a second, or by vowels, which a hand, a wave, the playing itself or a
//! phrase in time with the song moves. The resonances of the vowels are averages of what
//! Peterson and Barney measured in 1952. All other numbers are chosen.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Howler = @This();
const tau = std.math.tau;

pub const Driver = enum {
    straight,
    small,
    big,
    amp,
    fuzz,
    pub const names = [_][]const u8{ "Straight", "Small horn", "Big horn", "Tube amp", "Fuzz horn" };
    const Make = struct { circuit: studio.Circuit = .opamp, low: f32 = 20, high: f32 = 20000, bell: f32 = 1500, db: f32 = 0, push: f32 = 0 };
    fn make(x: Driver) Make {
        return switch (x) {
            .straight => .{},
            .small => .{ .circuit = .class_ab, .low = 480, .high = 5000, .bell = 2100, .db = 6, .push = 3 },
            .big => .{ .circuit = .class_a, .low = 180, .high = 6500, .bell = 1300, .db = 4, .push = 0 },
            .amp => .{ .circuit = .triode, .low = 90, .high = 6000, .bell = 2600, .db = 3, .push = 6 },
            .fuzz => .{ .circuit = .germanium, .low = 220, .high = 7000, .bell = 1700, .db = 4, .push = 18 },
        };
    }
};
pub const Tube = enum {
    none,
    vinyl,
    rubber,
    wide,
    steel,
    pub const names = [_][]const u8{ "None", "Vinyl hose", "Rubber hose", "Wide pipe", "Steel pipe" };
    /// How much of the sound turns around at its ends, and which highs it loses there.
    fn make(x: Tube) [2]f32 {
        return switch (x) {
            .none => .{ 0, 8000 },
            .vinyl => .{ 0.38, 3000 },
            .rubber => .{ 0.26, 1500 },
            .wide => .{ 0.58, 2200 },
            .steel => .{ 0.82, 5200 },
        };
    }
};
pub const Mic = enum {
    straight,
    stage,
    ribbon,
    carbon,
    crystal,
    pub const names = [_][]const u8{ "Straight", "Stage", "Ribbon", "Carbon", "Harp" };
    const Make = struct { circuit: ?studio.Circuit = null, low: f32 = 20, high: f32 = 20000, bell: f32 = 3000, db: f32 = 0, push: f32 = 1 };
    fn make(x: Mic) Make {
        return switch (x) {
            .straight => .{},
            .stage => .{ .low = 85, .high = 14000, .bell = 4800, .db = 5 },
            .ribbon => .{ .low = 40, .high = 7500, .bell = 320, .db = 2 },
            .carbon => .{ .circuit = .germanium, .low = 300, .high = 3300, .bell = 1900, .db = 6, .push = 2.5 },
            .crystal => .{ .circuit = .triode, .low = 160, .high = 5200, .bell = 2700, .db = 7, .push = 3 },
        };
    }
};
pub const Motion = enum {
    auto,
    voice,
    hand,
    wave,
    touch,
    words,
    pub const names = [_][]const u8{ "Auto", "Voice", "Hand", "Wave", "Touch", "Words" };
};
pub const Model = enum {
    stage,
    practice,
    harp,
    drain,
    mouth,
    pub const names = [_][]const u8{ "Stage rig", "Practice box", "Harp box", "Drain pipe", "Bare mouth" };
    fn make(m: Model) struct { Driver, Tube, Mic } {
        return switch (m) {
            .stage => .{ .big, .vinyl, .stage },
            .practice => .{ .small, .rubber, .stage },
            .harp => .{ .amp, .vinyl, .crystal },
            .drain => .{ .fuzz, .steel, .carbon },
            .mouth => .{ .straight, .none, .straight },
        };
    }
};

/// The first three resonances in hertz.
const Vowel = [3]f32;
pub const vowel_names = [_][]const u8{ "OO", "U", "OH", "AW", "AH", "UH", "AE", "EH", "IH", "EE", "ER", "MM" };
const V = enum(u8) { oo, u, oh, aw, ah, uh, ae, eh, ih, ee, er, mm };
const vowels = [_]Vowel{
    .{ 300, 870, 2240 },
    .{ 440, 1020, 2240 },
    .{ 500, 880, 2500 },
    .{ 570, 840, 2410 },
    .{ 730, 1090, 2440 },
    .{ 640, 1190, 2390 },
    .{ 660, 1720, 2410 },
    .{ 530, 1840, 2480 },
    .{ 390, 1990, 2550 },
    .{ 270, 2290, 3010 },
    .{ 490, 1350, 1690 },
    .{ 250, 1050, 2200 },
};
/// From one vowel to another, with the lips closed so far at the beginning and the end.
const Syllable = struct { from: V, to: V, on: f32 = 0, off: f32 = 0, by: f32 = 0.4 };
const wah = Syllable{ .from = .oo, .to = .ah, .on = 0.6, .off = 0.3 };
const why = Syllable{ .from = .oo, .to = .ah, .on = 0.6, .by = 0.3 };
const phrases = [_][]const Syllable{
    &.{wah},
    &.{ wah, .{ .from = .ah, .to = .oo, .off = 0.7 } },
    &.{.{ .from = .ee, .to = .ae, .on = 0.4, .off = 0.2 }},
    &.{ .{ .from = .oh, .to = .oo, .by = 0.8 }, .{ .from = .ee, .to = .ae, .on = 0.4, .by = 0.5 } },
    &.{.{ .from = .eh, .to = .ee, .on = 0.3, .by = 0.8 }},
    &.{ .{ .from = .ah, .to = .ee, .on = 1, .by = 0.7 }, .{ .from = .oh, .to = .oo, .by = 0.8 }, .{ .from = .ah, .to = .ee, .on = 1, .by = 0.7 }, .{ .from = .mm, .to = .mm, .on = 1, .off = 1 } },
    &.{ why, .{ .from = .ah, .to = .ee, .by = 0.6 }, .{ .from = .oh, .to = .oo, .by = 0.8 }, why },
    &.{.{ .from = .ih, .to = .ah, .on = 0.7, .by = 0.15 }},
    &.{ .{ .from = .ah, .to = .ah, .on = 1, .by = 0.1 }, .{ .from = .eh, .to = .eh }, .{ .from = .ee, .to = .ee }, .{ .from = .oh, .to = .oh }, .{ .from = .oo, .to = .oo, .off = 1 } },
    &.{ .{ .from = .mm, .to = .ah, .on = 1, .by = 0.3 }, .{ .from = .mm, .to = .ah, .on = 1, .by = 0.3 }, .{ .from = .ih, .to = .ee, .on = 0.6 }, .{ .from = .ih, .to = .ee, .on = 0.6 } },
};
pub const phrase_names = [_][]const u8{ "Wah", "Wah oo", "Yeah", "Oh yeah", "Hey", "My oh my", "Why oh why", "La", "A E I O U", "Mama ee ee" };

const order = 12;
pub const Row = @Vector(order, f32);
/// The pipes of the mouth. They are so long that a sound needs two frames of a twelve
/// kilohertz recording to go to and fro in one. At another rate it takes more frames, and
/// what lies above six kilohertz is a mirror image, which filters keep out.
pub const Mouth = struct {
    /// Frames for a way there and back.
    long: usize,
    now: Row = @splat(0),
    goal: Row = @splat(0),
    step: Row = @splat(0),
    gain: f32 = 1,
    rise: f32 = 0,
    left: usize = 0,
    at: usize = 0,
    past: [order][most]Pair = @splat(@splat(both(0))),
    const most = 32;

    pub fn of(rate: f32) Mouth {
        const half = std.math.clamp(@round(rate / 24000), 1, most / 2);
        return .{ .long = 2 * @as(usize, @intFromFloat(half)) };
    }
    /// The rate at which the resonances are counted.
    pub fn speed(m: *const Mouth, rate: f32) f32 {
        return rate / @as(f32, @floatFromInt(m.long));
    }
    /// So wide the pipes are after so many frames.
    pub fn set(m: *Mouth, goal: Row, frames: usize) void {
        const edge: Row = @splat(0.998);
        m.goal = @min(edge, @max(-edge, goal));
        m.left = frames;
        const share = 1 / @as(f32, @floatFromInt(frames));
        m.step = (m.goal - m.now) * @as(Row, @splat(share));
        // As loud as what goes in, for a sound with all frequencies in it.
        const one: Row = @splat(1);
        m.rise = (@sqrt(@reduce(.Mul, one - m.goal * m.goal)) - m.gain) * share;
    }
    pub fn tick(m: *Mouth, x: Pair) Pair {
        if (m.left > 0) {
            m.left -= 1;
            m.now += m.step;
            m.gain += m.rise;
        }
        const k: [order]f32 = m.now;
        var y = x * both(m.gain);
        var i: usize = order;
        while (i > 0) {
            i -= 1;
            const back = m.past[i][m.at];
            y -= both(k[i]) * back;
            if (i + 1 < order) m.past[i + 1][m.at] = both(k[i]) * y + back;
        }
        m.past[0][m.at] = y;
        m.at += 1;
        if (m.at == m.long) m.at = 0;
        return y;
    }
};
/// The pipes that ring like these resonances, each with its width in hertz.
fn pipes(hz: [5]f32, wide: [5]f32, speed: f32) Row {
    var a: [order + 1]f32 = @splat(0);
    a[0] = 1;
    for (hz, wide, 0..) |f, b, n| {
        const r = @exp(-std.math.pi * b / speed);
        const c1 = -2 * r * @cos(tau * @min(f, 0.47 * speed) / speed);
        const c2 = r * r;
        var i = 2 * n + 2;
        while (i > 0) : (i -= 1) a[i] += c1 * a[i - 1] + if (i > 1) c2 * a[i - 2] else 0;
    }
    var k: [order]f32 = @splat(0);
    var i: usize = 10;
    while (i > 0) : (i -= 1) {
        const x = a[i];
        k[i - 1] = x;
        const less = 1 / @max(1e-6, 1 - x * x);
        const old = a;
        for (1..i) |j| a[j] = (old[j] - x * old[i - j]) * less;
    }
    return k;
}
/// The pipes that ring like a voice, by how much it is like itself a little later.
fn pipesOf(r: *const [order + 1]f32) Row {
    var a: [order + 1]f64 = @splat(0);
    var k: [order]f32 = @splat(0);
    a[0] = 1;
    var left: f64 = r[0];
    for (1..order + 1) |i| {
        if (!(left > 1e-12)) break;
        var sum: f64 = 0;
        for (0..i) |j| sum += a[j] * r[i - j];
        const x = std.math.clamp(-sum / left, -0.998, 0.998);
        const old = a;
        for (1..i) |j| a[j] = old[j] + x * old[i - j];
        a[i] = x;
        left *= 1 - x * x;
        k[i - 1] = @floatCast(x);
    }
    return k;
}
/// Listens to the shape of a voice.
pub const Listener = struct {
    past: [2 * room]f32 = @splat(0),
    at: usize = 0,
    skip: usize = 0,
    clock: usize = 0,
    dull: [2]d.Svf = @splat(.{}),
    last: f32 = 0,
    const room = 1024;
    const wide = 600;
    /// Numbers between two looks, of 24000 a second.
    pub const hop = 120;
    const window = blk: {
        @setEvalBranchQuota(20000);
        var a: [wide]f32 = undefined;
        for (&a, 0..) |*x, i| x.* = 0.5 - 0.5 * @cos(tau * (@as(f32, @floatFromInt(i)) + 0.5) / wide);
        break :blk a;
    };
    /// True when it is time to look.
    pub fn push(l: *Listener, setup: *const d.Svf.Setup, x: f32, every: usize) bool {
        var y = both(x);
        for (&l.dull) |*f| y = f.tick(setup, y);
        l.skip += 1;
        if (l.skip < every) return false;
        l.skip = 0;
        // The cords give less of the highs, and that is not the mouth's doing.
        l.past[l.at] = y[0] - 0.94 * l.last;
        l.past[l.at + room] = l.past[l.at];
        l.last = y[0];
        l.at = (l.at + 1) % room;
        l.clock = (l.clock + 1) % hop;
        return l.clock == 0;
    }
    /// The pipes, or null while it is silent. A larger `size` is a smaller mouth.
    pub fn look(l: *const Listener, size: f32) ?Row {
        var x: [wide]f32 = undefined;
        for (&x, l.past[l.at + room - wide ..][0..wide], window) |*y, v, w| y.* = v * w;
        var r: [2 * order * 2 + 3]f32 = undefined;
        const lags: usize = @min(r.len, @as(usize, @intFromFloat(2 * order * size)) + 3);
        const Eight = @Vector(8, f32);
        for (r[0..lags], 0..) |*y, lag| {
            var sum: Eight = @splat(0);
            var i: usize = 0;
            while (i + lag + 8 <= wide) : (i += 8) sum += @as(Eight, x[i..][0..8].*) * @as(Eight, x[i + lag ..][0..8].*);
            var rest = @reduce(.Add, sum);
            while (i + lag < wide) : (i += 1) rest += x[i] * x[i + lag];
            y.* = rest;
        }
        if (!(r[0] > 1e-6)) return null;
        var own: [order + 1]f32 = undefined;
        for (&own, 0..) |*y, i| {
            const place = 2 * size * @as(f32, @floatFromInt(i));
            const n: usize = @intFromFloat(place);
            const t = place - @as(f32, @floatFromInt(n));
            const before = r[if (n == 0) 1 else n - 1];
            const a = r[n];
            const b = r[n + 1];
            const c = r[@min(n + 2, lags - 1)];
            const c1 = (b - before) * 0.5;
            const c2 = before - a * 2.5 + b * 2 - c * 0.5;
            const c3 = (c - before) * 0.5 + (a - b) * 1.5;
            // Blurred by some 60 Hz, so that no single overtone is taken for a resonance.
            const blur = tau * 60 * @as(f32, @floatFromInt(i)) / 12000;
            y.* = (((c3 * t + c2) * t + c1) * t + a) * @exp(-0.5 * blur * blur);
        }
        own[0] *= 1.0005;
        return pipesOf(&own);
    }
};

fn orOwn(comptime names: []const []const u8) []const []const u8 {
    return &([_][]const u8{"Model"} ++ names[0..names.len].*);
}
pub const info = Info{
    .name = "Howler Monkey",
    .what = "Modular talk box",
    .words = "talkbox talk box voice vowel formant mouth tube hose wah speak vocal horn robot lpc speech auto-wah phrase",
    .side = "Voice",
    .cv = "Mouth",
    .whole = true,
    .mix = 100,
    .params = &.{
        d.choice("MODEL", &Model.names, 0),
        d.choice("DRIVER", orOwn(&Driver.names), 0),
        d.choice("TUBE", orOwn(&Tube.names), 0),
        d.choice("MIC", orOwn(&Mic.names), 0),
        d.range("DRIVE DB", -12, 36, 6),
        d.curved("TUBE CM", 10, 400, 120),
        d.choice("MOTION", &Motion.names, 0),
        d.choice("VOWEL A", &vowel_names, 0),
        d.choice("VOWEL B", &vowel_names, 4),
        d.knob("MORPH", 0),
        d.knob("DEPTH", 100),
        .{ .name = "SPEED HZ", .min = 5, .max = 1200, .initial = 200, .log = true, .digits = 2 },
        d.choice("SYNC", &d.sync_names, 6),
        d.choice("SHAPE", &d.shapes, 0),
        d.choice("PHRASE", &phrase_names, 0),
        d.tenths("SIZE", -120, 120, 0),
        d.knob("FOCUS", 50),
        d.knob("LIPS", 85),
        d.knob("CRISP", 40),
        d.knob("BREATH", 0),
        d.knob("NEAR", 25),
        d.tenths("OUT DB", -240, 240, 0),
    },
};

curves: *const [studio.Circuit.count]studio.Curve,
rate: f32,
driver: Driver = .straight,
tube: Tube = .none,
mic: Mic = .straight,
built: bool = false,
twice: d.Twice = .{},
stage: studio.Stage,
push: f32 = 1,
pull: f32 = 1,
horn: [4]d.Svf = @splat(.{}),
horn_setups: [4]d.Svf.Setup = @splat(.{}),
hose: d.Line,
turned: f32 = 0,
lost: f32 = 0,
loss: Pair = both(0),
length: f32 = 100,
wanted: f32 = 100,
mouth: Mouth,
/// What lies above the mouth is kept out before and behind it.
top: [4]d.Svf = @splat(.{}),
top_setup: d.Svf.Setup,
listener: Listener = .{},
ear_setup: d.Svf.Setup = .{},
every: usize,
hiss: [2]d.Svf = @splat(.{}),
hiss_setup: d.Svf.Setup,
head: [4]d.Svf = @splat(.{}),
head_setups: [4]d.Svf.Setup = @splat(.{}),
near: d.Svf.Setup = .{},
capsule: ?studio.Stage = null,
heat: f32 = 1,
lfo: d.Lfo = .{},
noise: d.Noise = .{},
motion: Motion = .words,
/// Resonances as they are now, on a scale of octaves, and how far the lips are closed.
tongue: [3]f32 = .{ 9, 10, 11 },
shut: f32 = 0,
hop: usize,
count: usize = 0,
dry_past: [d.Twice.delay]Pair = @splat(both(0)),
dry_at: usize = 0,
dry_now: Pair = both(0),
/// How loud the instrument is, how loud the voice, and how loud each has been lately.
play: f32 = 0,
play_top: f32 = 0.05,
voice: f32 = 0,
voice_top: f32 = 0.05,
open: f32 = 1,
fast: f32 = 0,
slow: f32 = 0,
forget: f32 = 0,
gone: f32 = 0,
shape: usize = 0,
a: usize = 0,
b: usize = 0,
phrase: usize = 0,
morph: f32 = 0,
depth: f32 = 0,
size: f32 = 1,
focus: f32 = 1,
lips: f32 = 0,
consonants: f32 = 0,
breath: f32 = 0,
gain: f32 = 1,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Howler {
    const curves = studio.curves();
    const mouth = Mouth.of(rate);
    return .{
        .curves = curves,
        .rate = rate,
        .stage = .{ .curve = &curves[0] },
        .hose = try .init(alloc, 0.026 * rate),
        .mouth = mouth,
        .top_setup = .init(.low, 0.42 * mouth.speed(rate), std.math.sqrt1_2, 0, rate),
        .every = mouth.long / 2,
        .hiss_setup = .init(.high, 4500, std.math.sqrt1_2, 0, rate),
        .hop = @max(8, @as(usize, @intFromFloat(rate / 1000))),
        .fast = d.reach(3, rate),
        .slow = d.reach(70, rate),
        .forget = d.reach(6000, rate),
        .gone = d.reach(20, rate),
    };
}
pub fn deinit(s: *Howler, alloc: std.mem.Allocator) void {
    s.hose.deinit(alloc);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
pub fn dry(s: *const Howler, _: Pair) Pair {
    return s.dry_now;
}
fn chosen(comptime T: type, of: usize, own: T) T {
    return if (of == 0) own else @fromBackingInt(@intCast(of - 1));
}
pub fn begin(s: *Howler, p: Reader(info.params), c: *const Clock) void {
    const driver, const tube, const mic = @as(Model, @fromBackingInt(@intCast(p.pick("MODEL")))).make();
    s.build(chosen(Driver, p.pick("DRIVER"), driver), chosen(Tube, p.pick("TUBE"), tube), chosen(Mic, p.pick("MIC"), mic));
    const made = s.driver.make();
    s.push = d.linear(p.get("DRIVE DB") + made.push + 6);
    // A sound of usual loudness comes out about as loud at any setting.
    s.pull = @sqrt(1 + 0.03 * s.push * s.push) / s.push;
    s.wanted = @max(2, 2 * p.get("TUBE CM") * 0.01 / 343 * s.rate);
    if (!s.built) s.length = s.wanted;
    s.built = true;
    s.near = .init(.low_shelf, 220, std.math.sqrt1_2, p.part("NEAR") * 12, s.rate);
    const motion: Motion = @fromBackingInt(@intCast(p.pick("MOTION")));
    s.motion = switch (motion) {
        .auto => if (c.sided) .voice else .words,
        .voice => if (c.sided) .voice else .hand,
        else => motion,
    };
    s.lfo.begin(c, p.get("SPEED HZ"), p.pick("SYNC"));
    s.shape = p.pick("SHAPE");
    s.a = p.pick("VOWEL A");
    s.b = p.pick("VOWEL B");
    s.phrase = p.pick("PHRASE");
    s.morph = p.part("MORPH");
    s.depth = p.part("DEPTH");
    s.size = p.get("SIZE") / 12;
    s.focus = @exp2(1 - 2 * p.part("FOCUS"));
    s.lips = p.part("LIPS");
    s.consonants = p.part("CRISP");
    s.breath = p.part("BREATH");
    s.gain = p.gain("OUT DB");
    s.ear_setup = .init(.low, 5000 / @max(1, @exp2(s.size)), std.math.sqrt1_2, 0, s.rate);
}
fn build(s: *Howler, driver: Driver, tube: Tube, mic: Mic) void {
    if (s.built and s.driver == driver and s.tube == tube and s.mic == mic) return;
    const flat = std.math.sqrt1_2;
    if (!s.built or s.driver != driver) {
        const m = driver.make();
        s.stage = .{ .curve = &s.curves[@backingInt(m.circuit)] };
        s.stage.set(m.circuit, 0, 2 * s.rate);
        s.horn_setups = .{ .init(.high, m.low, flat, 0, s.rate), .init(.high, m.low, flat, 0, s.rate), .init(.bell, m.bell, 1, m.db, s.rate), .init(.low, m.high, flat, 0, s.rate) };
    }
    if (!s.built or s.mic != mic) {
        const m = mic.make();
        s.head_setups = .{ .init(.high, m.low, flat, 0, s.rate), .init(.bell, m.bell, 0.9, m.db, s.rate), .init(.low, m.high, flat, 0, s.rate), .init(.high, 12, flat, 0, s.rate) };
        s.heat = m.push;
        s.capsule = null;
        if (m.circuit) |k| {
            s.capsule = .{ .curve = &s.curves[@backingInt(k)] };
            s.capsule.?.set(k, 0, s.rate);
        }
    }
    s.driver = driver;
    s.tube = tube;
    s.mic = mic;
    s.turned, const corner = tube.make();
    s.lost = d.corner(corner, s.rate);
}
fn glide(x: f32) f32 {
    const y = std.math.clamp(x, 0, 1);
    return y * y * (3 - 2 * y);
}
/// Where the mouth goes now, once a millisecond.
fn move(s: *Howler, cv: f32) void {
    var from: usize = s.a;
    var to: usize = s.b;
    var part = s.morph + cv;
    var shut: f32 = 0;
    var size = s.size;
    switch (s.motion) {
        .wave => part += s.depth * (0.5 + 0.5 * s.lfo.at(s.shape, 0)),
        .touch => part += s.depth * @min(1, s.play / @max(0.01, s.play_top)),
        .words => {
            const list = phrases[@min(s.phrase, phrases.len - 1)];
            const now = &list[s.lfo.cycle % list.len];
            const u: f32 = @floatCast(s.lfo.phase);
            from = @backingInt(now.from);
            to = @backingInt(now.to);
            part = glide(u / now.by);
            shut = @max(now.on * (1 - glide(u / 0.14)), now.off * glide((u - 0.82) / 0.18)) * s.depth;
            size += 0.5 * cv;
        },
        else => {},
    }
    part = std.math.clamp(part, 0, 1);
    s.shut += (shut - s.shut) * 0.12;
    var hz: [5]f32 = undefined;
    const small = @exp2(std.math.clamp(size, -1.5, 1.5));
    for (&s.tongue, vowels[from], vowels[to], 0..) |*x, a, b, i| {
        const goal = @log2(a) + (@log2(b) - @log2(a)) * part;
        // A tongue is not that fast.
        x.* += (goal - x.*) * 0.12;
        hz[i] = @exp2(x.*) * small;
    }
    hz[0] += (220 - hz[0]) * @min(0.9, s.shut * 0.7);
    hz[3] = 3500 * small;
    hz[4] = 4600 * small;
    var wide = [5]f32{ 70, 90, 130, 200, 280 };
    for (&wide) |*w| w.* *= s.focus * (1 + s.shut);
    s.mouth.set(pipes(hz, wide, s.mouth.speed(s.rate)), s.hop);
}
fn bend(s: *Howler, x: Pair) Pair {
    return s.stage.tick(x * both(s.push));
}
pub fn tick(s: *Howler, in: Pair, side: Pair, cv: f32) Pair {
    s.dry_now = s.dry_past[s.dry_at];
    s.dry_past[s.dry_at] = in;
    s.dry_at = (s.dry_at + 1) % d.Twice.delay;
    // The driver, which plays into a chamber in front of the tube.
    const loud = d.loudest(in);
    s.play += (loud - s.play) * if (loud > s.play) s.fast else s.slow;
    s.play_top = @max(s.play, s.play_top + (0.02 - s.play_top) * s.forget);
    var x = in;
    if (s.driver == .straight) {
        const pair = s.twice.rise(x);
        x = s.twice.fall(pair);
    } else {
        for (s.horn[0..2], s.horn_setups[0..2]) |*f, *setup| x = f.tick(setup, x);
        x = s.twice.run(x, s, bend) * both(s.pull);
        for (s.horn[2..], s.horn_setups[2..]) |*f, *setup| x = f.tick(setup, x);
    }
    if (s.breath > 0) x += s.noise.pair() * both(s.breath * s.play * 0.7);
    // The tube is closed at the driver and open at the mouth, where the wave turns over.
    s.length += (s.wanted - s.length) * s.gone * 0.2;
    if (s.turned > 0) {
        const back = s.hose.smooth(s.length);
        s.loss += (back - s.loss) * both(s.lost);
        x -= s.loss * both(s.turned);
    }
    s.hose.push(x);
    x *= both(@sqrt(1 - s.turned * s.turned));
    // The mouth.
    const sung = s.motion == .voice;
    s.lfo.next();
    s.count += 1;
    if (s.count >= s.hop) {
        s.count = 0;
        if (!sung) s.move(cv);
    }
    var said = both(0);
    if (sung) {
        const voice = 0.5 * (side[0] + side[1]);
        const size = @exp2(std.math.clamp(s.size + 0.5 * cv, -1, 1));
        if (s.listener.push(&s.ear_setup, voice, s.every)) {
            if (s.listener.look(size)) |k| s.mouth.set(k, Listener.hop * s.every);
        }
        const level = @abs(voice);
        s.voice += (level - s.voice) * if (level > s.voice) s.fast else s.slow;
        s.voice_top = @max(s.voice, s.voice_top + (0.02 - s.voice_top) * s.forget);
        var high = side;
        for (&s.hiss) |*f| high = f.tick(&s.hiss_setup, high);
        said = high * both(s.consonants * 2);
    }
    const wish = 1 - s.lips * (1 - if (sung) @min(1, 1.6 * s.voice / @max(0.01, s.voice_top)) else 1 - 0.95 * s.shut);
    s.open += (wish - s.open) * s.fast;
    for (s.top[0..2]) |*f| x = f.tick(&s.top_setup, x);
    x = s.mouth.tick(x) * both(s.open);
    for (s.top[2..]) |*f| x = f.tick(&s.top_setup, x);
    x += said;
    // The microphone.
    x = s.head[0].tick(&s.near, x);
    for (s.head[1..3], s.head_setups[1..3]) |*f, *setup| x = f.tick(setup, x);
    if (s.capsule) |*stage| x = stage.tick(x * both(s.heat)) * both(1 / s.heat);
    x = s.head[3].tick(&s.head_setups[0], x);
    return x * both(s.gain);
}
