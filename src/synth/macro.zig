//! Chameleon: eighteen small sound engines behind the same three knobs, after the idea
//! of the macro oscillators in modular systems. HARMON chooses what the sound is made
//! of, TIMBRE how bright it is and MORPH its character. What that comes to is
//! different for each engine. Some of them sound as long as they are asked to, and the
//! later ones are struck by the gate and die away by themselves.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Macro = @This();

pub const Engine = enum {
    pair,
    folded,
    fm,
    formant,
    harmonics,
    distorted,
    chord,
    vowel,
    swarm,
    noise,
    dust,
    chaos,
    bits,
    string,
    bell,
    kick,
    snare,
    hat,
    /// Whether it dies away by itself after each gate.
    pub fn struck(e: Engine) bool {
        return @backingInt(e) >= @backingInt(Engine.string);
    }
};
pub const names = [_][]const u8{ "Two waves", "Folded", "FM", "Formants", "Overtones", "Bent phase", "Chord", "Vowels", "Swarm", "Noise", "Dust", "Chaos", "Bits", "String", "Bell", "Kick", "Snare", "Hat" };

pub const Params = struct {
    engine: Engine = .pair,
    harmonics: f32 = 0.3,
    timbre: f32 = 0.5,
    morph: f32 = 0.5,
    /// How long a struck engine rings, in seconds.
    decay: f32 = 0.6,
    spread: f32 = 0.4,
};
/// Brings all of them to about the same loudness.
fn trim(e: Engine) f32 {
    return switch (e) {
        .pair => 0.46,
        .folded => 0.5,
        .fm => 0.43,
        .formant => 0.65,
        .harmonics => 0.55,
        .distorted => 0.56,
        .chord => 0.6,
        .vowel => 2.8,
        .swarm => 1.3,
        .noise => 0.5,
        .dust => 1,
        .chaos => 0.55,
        .bits => 0.65,
        .string => 1.3,
        .bell => 0.75,
        .kick => 0.5,
        .snare => 0.9,
        .hat => 1.6,
    };
}

const partials = 24;
const swarm = 8;
const modes = 12;
const longest = 8192;
/// How often what moves slowly is worked out.
const pace = 32;

phases: [swarm]f32 = .{ 0, 0.37, 0.71, 0.13, 0.59, 0.89, 0.23, 0.47 },
engine: ?Engine = null,
turn: u8 = 0,
seed: u32 = 0x3c6ef372,
/// Loudness of a struck sound, and how much of it is left after a frame.
level: f32 = 0,
keep: f32 = 0,
hard: f32 = 1,
/// What does not die away is as loud as the key was hard, without a step.
loud: f32 = 1,
/// Frames since it was struck.
age: f32 = 0,
fresh: bool = true,
before: f32 = 0,
/// What the blocker of standing voltage keeps.
in: Pair = m.both(0),
out: Pair = m.both(0),
weights: [partials]f32 = @splat(0),
drift: [swarm]f32 = @splat(0),
bands: [4]Band = @splat(.{}),
held: f32 = 0,
next_value: f32 = 0.37,
clock: f32 = 0,
/// Tones that turn, for the bell.
re: @Vector(modes, f32) = @splat(0),
im: @Vector(modes, f32) = @splat(0),
turn_re: @Vector(modes, f32) = @splat(0),
turn_im: @Vector(modes, f32) = @splat(0),
sides: [2]@Vector(modes, f32) = @splat(@splat(0)),
line: [longest]f32 = @splat(0),
head: usize = 0,
low: f32 = 0,
pass: f32 = 0,
pass_in: f32 = 0,

const Band = struct {
    a: f32 = 0,
    b: f32 = 0,
    g: f32 = 0,
    k: f32 = 1,
    d: f32 = 0,
    fn set(f: *Band, hz: f32, q: f32, rate: f32) void {
        f.g = @tan(std.math.pi * m.clamp(hz, 10, 0.45 * rate) / rate);
        f.k = 1 / q;
        f.d = 1 / (1 + f.g * (f.g + f.k));
    }
    /// The low end, the middle as loud as it went in, and the high end.
    fn tick(f: *Band, x: f32) [3]f32 {
        const v3 = x - f.b;
        const v1 = f.d * (f.a + f.g * v3);
        const v2 = f.b + f.g * v1;
        f.a = 2 * v1 - f.a;
        f.b = 2 * v2 - f.b;
        return .{ v2, f.k * v1, x - f.k * v1 - v2 };
    }
};

pub fn restart(v: *Macro) void {
    v.phases = (Macro{}).phases;
}
pub fn strike(v: *Macro, p: *const Params, hz: f32, velocity: f32, rate: f32) void {
    v.seed = v.seed *% 1664525 +% @as(u32, @bitCast(hz)) +% 1;
    v.hard = velocity;
    v.age = 0;
    v.turn = 0;
    if (!p.engine.struck()) {
        v.restart();
        // A flock that took off in step would stay so for a while.
        if (p.engine == .swarm) for (&v.phases) |*x| {
            x.* = m.unit(&v.seed);
        };
        return;
    }
    v.enter(p.engine);
    v.level = velocity;
    @memset(&v.phases, 0);
    switch (p.engine) {
        .string => v.pluck(p, hz, velocity, rate),
        .bell => {
            // Where it is hit decides which of the tones sound.
            const place = 0.08 + 0.42 * p.harmonics;
            var push: [modes]f32 = undefined;
            for (&push, 0..) |*x, i| {
                const n = m.fl(i + 1);
                x.* = velocity * @sin(m.pi * n * place) / std.math.pow(f32, n, 1.6 - 1.5 * m.clamp(p.timbre * (0.5 + 0.5 * velocity), 0, 1));
            }
            v.re += push;
        },
        else => {},
    }
}
pub fn release(_: *Macro) void {}

/// What the engine before has left would be noise to another.
fn enter(v: *Macro, e: Engine) void {
    if (v.engine == e) return;
    v.engine = e;
    // Chaos counts its values there.
    v.phases[1] = m.wrap(v.phases[1]);
    v.fresh = true;
    v.turn = 0;
    v.level = 0;
    v.bands = @splat(.{});
    v.re = @splat(0);
    v.im = @splat(0);
    v.line = @splat(0);
    v.low = 0;
    v.pass = 0;
    v.pass_in = 0;
    v.before = 0;
    v.held = 0;
}
fn noise(v: *Macro) f32 {
    return 2 * m.unit(&v.seed) - 1;
}
fn blep(t: f32, dt: f32) f32 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1;
    }
    if (t > 1 - dt) {
        const x = (t - 1) / dt;
        return x * x + x + x + 1;
    }
    return 0;
}
fn saw(t: f32, dt: f32) f32 {
    return 2 * t - 1 - blep(t, dt);
}
fn pulse(t: f32, width: f32, dt: f32) f32 {
    const w = m.clamp(width, 0.02, 0.98);
    return saw(t, dt) - saw(m.wrap(t + w), dt) + 1 - 2 * w;
}
/// From a triangle over a saw to a pulse that gets narrow.
fn shaped(t: f32, shape: f32, dt: f32) f32 {
    const triangle = 1 - 4 * @abs(m.wrap(t + 0.25) - 0.5);
    if (shape < 0.33) return m.lerp(triangle, saw(t, dt), shape * 3);
    if (shape < 0.66) return m.lerp(saw(t, dt), pulse(t, 0.5, dt), (shape - 0.33) * 3);
    return pulse(t, 0.5 - 1.3 * (shape - 0.66), dt);
}
fn go(phase: *f32, step: f32) void {
    phase.* = m.wrap(phase.* + m.clamp(step, 0, 0.49));
}

/// Half steps of four voices, from one note over fifths to wide chords.
pub const chords = [_][4]f32{ .{ 0, 0.1, 11.95, 12 }, .{ 0, 7, 12, 19 }, .{ 0, 5, 7, 12 }, .{ 0, 3, 7, 12 }, .{ 0, 3, 7, 10 }, .{ 0, 3, 10, 14 }, .{ 0, 2, 7, 11 }, .{ 0, 4, 11, 14 }, .{ 0, 4, 7, 11 }, .{ 0, 4, 7, 10 }, .{ 0, 4, 7, 12 } };
const ratios = [_]f32{ 0.5, 1, 1.5, 2, 3, 4, 5, 1.414, 2.756, 7, 3.51, 9, 5.404, 11 };
/// The first three resonances of a mouth.
const mouths = [_][3]f32{ .{ 270, 2290, 3010 }, .{ 390, 1990, 2550 }, .{ 530, 1840, 2480 }, .{ 730, 1090, 2440 }, .{ 570, 840, 2410 }, .{ 440, 1020, 2240 }, .{ 300, 870, 2240 } };
/// Tones of a bar, a bell, a plate and a string.
const bodies = [_][modes]f32{
    .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 },
    .{ 1, 2.76, 5.4, 8.93, 13.34, 18.64, 24.8, 31.9, 39.8, 48.6, 58.2, 68.7 },
    .{ 0.5, 1, 1.183, 1.506, 2, 2.514, 2.662, 3.011, 4.166, 5.433, 6.796, 8.215 },
    .{ 1, 1.58, 2.24, 2.92, 3.16, 4.1, 4.74, 5.39, 6.21, 7.05, 8.13, 9.4 },
};

/// `cable` is added to the timbre.
pub fn tick(v: *Macro, given: *const Params, hz: f32, cable: f32, rate: f32) Pair {
    v.enter(given.engine);
    var p = given.*;
    p.timbre = m.clamp(p.timbre + cable, 0, 1);
    const slow = v.turn == 0;
    v.turn = (v.turn + 1) % pace;
    const dt = m.clamp(hz / rate, 0, 0.45);
    v.loud += (v.hard - v.loud) * @min(1, 500 / rate);
    const own = trim(p.engine) * if (p.engine.struck()) 1 else v.loud;
    const y = switch (p.engine) {
        .pair => m.both(v.pair(&p, dt)),
        .folded => m.both(v.folded(&p, dt)),
        .fm => m.both(v.twoTones(&p, dt)),
        .formant => m.both(v.formants(&p, hz, dt, rate)),
        .harmonics => m.both(v.overtones(&p, dt, slow)),
        .distorted => m.both(v.distorted(&p, dt)),
        .chord => v.chord(&p, dt),
        .vowel => m.both(v.vowel(&p, dt, rate, slow)),
        .swarm => v.flock(&p, dt, rate),
        .noise => m.both(v.hiss(&p, hz, rate, slow)),
        .dust => m.both(v.dust(&p, hz, rate, slow)),
        .chaos => m.both(v.chaos(&p, dt)),
        .bits => m.both(v.binary(&p, dt)),
        .string => m.both(v.string(&p, hz, rate)),
        .bell => v.bell(&p, hz, rate, slow),
        .kick => m.both(v.kick(&p, hz, rate)),
        .snare => m.both(v.snare(&p, hz, rate, slow)),
        .hat => m.both(v.hat(&p, hz, rate, slow)),
    } * m.both(own);
    v.age += 1;
    v.fresh = false;
    v.out = y - v.in + m.both(1 - m.tau * 6 / rate) * v.out;
    v.in = y;
    return @max(m.both(-1.5), @min(m.both(1.5), v.out));
}
fn pair(v: *Macro, p: *const Params, dt: f32) f32 {
    // First a few cents apart, then up to an octave.
    const h = p.harmonics;
    const half = if (h < 0.5) h * h * 1.6 else @round((h - 0.5) * 24) + 0.06;
    const other = @min(0.45, dt * m.semitones(half));
    const a = shaped(v.phases[0], p.timbre, dt);
    const b = shaped(v.phases[1], p.timbre, other);
    go(&v.phases[0], dt);
    go(&v.phases[1], other);
    return a * (1 - 0.5 * p.morph) + b * (p.morph * 0.7);
}
fn folded(v: *Macro, p: *const Params, dt: f32) f32 {
    var sum: f32 = 0;
    for (0..4) |_| {
        const t = v.phases[0];
        const triangle = 1 - 4 * @abs(m.wrap(t + 0.25) - 0.5);
        const x = m.lerp(@sin(m.tau * t), triangle, p.morph);
        sum += m.fold((x + 0.6 * p.harmonics) * (0.5 + 5 * p.timbre * p.timbre));
        go(&v.phases[0], dt / 4);
    }
    return v.halved(sum / 4);
}
/// The mean of two frames, which takes away most of what folds back.
fn halved(v: *Macro, x: f32) f32 {
    const y = 0.5 * (x + v.before);
    v.before = x;
    return y;
}
fn twoTones(v: *Macro, p: *const Params, dt: f32) f32 {
    const ratio = ratios[@intFromFloat(m.clamp(p.harmonics * ratios.len, 0, ratios.len - 1))];
    // High keys take less, or they would only hiss.
    const index = p.timbre * p.timbre * @min(1.4, 0.06 / @max(1e-5, dt * ratio));
    var sum: f32 = 0;
    for (0..4) |_| {
        const around = p.morph * p.morph * 0.22 * v.held;
        v.held = 0.5 * (v.held + @sin(m.tau * (v.phases[1] + around)));
        sum += @sin(m.tau * (v.phases[0] + index * v.held));
        go(&v.phases[0], dt / 4);
        go(&v.phases[1], dt * ratio / 4);
    }
    return v.halved(sum / 4);
}
fn formants(v: *Macro, p: *const Params, hz: f32, dt: f32, rate: f32) f32 {
    const low = @max(hz, 160 * @exp2(4.6 * p.timbre));
    const high = @min(rate * 0.4, low * (1 + 4 * p.harmonics));
    const t = v.phases[0];
    // One burst in each cycle of the note, wide or short.
    const long = @max(1.5, (1.2 + 5 * p.morph));
    var y: f32 = 0;
    for ([_]f32{ low, high }, [_]f32{ 1, 0.6 }) |f, loud| {
        const x = t * @min(rate * 0.4, f) / hz;
        const all = @min(f / hz, long);
        if (x < all) y += loud * @sin(m.tau * x) * (0.5 + 0.5 * @cos(m.pi * x / all));
    }
    go(&v.phases[0], dt);
    return y;
}
fn overtones(v: *Macro, p: *const Params, dt: f32, slow: bool) f32 {
    if (slow) {
        const at = 1 + p.harmonics * 15;
        const wide = 0.6 + 6 * p.timbre;
        var sum: f32 = 0;
        for (&v.weights, 1..) |*w, n| {
            const off = (m.fl(n) - at) / wide;
            // Organ pipes stand an octave or a fifth apart, and nowhere else.
            const pipe: f32 = switch (n) {
                1, 2, 3, 4, 6, 8, 12, 16, 24 => 1,
                else => 1 - p.morph,
            };
            var goal = pipe * (@exp(-off * off) + 0.4 / m.fl(n * n));
            if (dt * m.fl(n) > 0.45) goal = 0;
            sum += goal * goal;
            v.drift[0] = 0;
            w.* = if (v.fresh) goal else w.* + (goal - w.*) * 0.3;
        }
        v.held = 1 / @sqrt(@max(0.05, sum));
    }
    // Each sine follows from the two before it.
    const a = m.tau * v.phases[0];
    const two = 2 * @cos(a);
    var last: f32 = 0;
    var s = @sin(a);
    var y: f32 = 0;
    for (v.weights) |w| {
        y += w * s;
        const next = two * s - last;
        last = s;
        s = next;
    }
    v.low += (v.held - v.low) * if (v.fresh) @as(f32, 1) else 0.003;
    go(&v.phases[0], dt);
    return y * v.low * 0.8;
}
fn distorted(v: *Macro, p: *const Params, dt: f32) f32 {
    var sum: f32 = 0;
    const knee = 0.5 - 0.48 * p.timbre;
    const ring = 1 + p.harmonics * 15;
    for (0..2) |_| {
        const t = v.phases[0];
        // The first half of a cosine in less and less time, or a higher tone that
        // starts again with each cycle and fades until its end.
        const bent = if (t < knee) 0.5 * t / knee else 0.5 + 0.5 * (t - knee) / (1 - knee);
        const plain = -@cos(m.tau * bent);
        const cry = (1 - t) * (1 - @cos(m.tau * t * ring * (0.3 + p.timbre))) - 0.5;
        sum += m.lerp(plain, 1.3 * cry, p.morph);
        go(&v.phases[0], dt / 2);
    }
    return v.halved(sum / 2);
}
fn chord(v: *Macro, p: *const Params, dt: f32) Pair {
    const set = &chords[@intFromFloat(m.clamp(p.harmonics * chords.len, 0, chords.len - 1))];
    var y = m.both(0);
    for (set, v.phases[0..4], 0..) |half, *phase, i| {
        // TIMBRE opens the chord: from the lowest on, its notes go up by an octave.
        const up = m.clamp(p.timbre * 4 - m.fl(i), 0, 1);
        const lifted = if (up > 0.5) half + 12 else half;
        const step = @min(0.45, dt * m.semitones(lifted));
        const x = shaped(phase.*, p.morph, step);
        // It is quiet at the moment when it leaps.
        const loud = @abs(2 * up - 1);
        y += m.pan(p.spread * (m.fl(i) * 2 / 3 - 1)) * m.both(x * 0.42 * loud);
        go(phase, step);
    }
    return y;
}
fn vowel(v: *Macro, p: *const Params, dt: f32, rate: f32, slow: bool) f32 {
    if (slow) {
        const x = m.clamp(p.harmonics, 0, 1) * (mouths.len - 1);
        const k: usize = @intFromFloat(@min(mouths.len - 2, @floor(x)));
        const size = @exp2(p.timbre * 1.4 - 0.7);
        for (v.bands[0..3], mouths[k], mouths[k + 1], [_]f32{ 8, 12, 14 }) |*b, one, two, q| b.set(size * m.lerp(one, two, x - m.fl(k)), q, rate);
    }
    // The cords open slowly and shut at once. The more air, the less they shut.
    const t = v.phases[0];
    const open: f32 = 0.6;
    const cords = if (t < open) @sin(m.pi * t / open) * t * 1.8 else 0;
    go(&v.phases[0], dt);
    const x = m.lerp(cords - 0.35, v.noise() * 0.6 * (0.3 + cords), p.morph * p.morph);
    var y: f32 = 0;
    for (v.bands[0..3], [_]f32{ 1.6, 1.3, 0.9 }) |*b, loud| y += loud * b.tick(x)[1];
    return 1.5 * y;
}
fn flock(v: *Macro, p: *const Params, dt: f32, rate: f32) Pair {
    var y = m.both(0);
    const far = 0.05 + p.harmonics * p.harmonics * 7;
    const follow = 1 - @exp(-(0.5 + 30 * p.morph * p.morph) / rate * 8);
    for (&v.phases, &v.drift, 0..) |*phase, *off, i| {
        // Each strives for a place of its own that changes all the time.
        if (m.unit(&v.seed) < 4 / rate or v.fresh) v.weights[i] = v.noise();
        off.* = if (v.fresh) v.weights[i] else off.* + (v.weights[i] - off.*) * follow;
        const step = @min(0.45, dt * m.semitones(far * off.*));
        const x = m.lerp(@sin(m.tau * phase.*), saw(phase.*, step), p.timbre);
        y += m.pan(p.spread * (m.fl(i % 2) * 2 - 1) * (0.3 + 0.1 * m.fl(i))) * m.both(0.33 * x);
        go(phase, step);
    }
    return y;
}
fn hiss(v: *Macro, p: *const Params, hz: f32, rate: f32, slow: bool) f32 {
    const q = 0.6 * @exp2(6.5 * p.morph);
    if (slow) v.bands[0].set(hz * @exp2(p.harmonics * 4), q, rate);
    v.clock += @min(1, hz * @exp2(7 * p.timbre) / rate);
    if (v.clock >= 1) {
        v.clock -= 1;
        v.held = v.noise();
    }
    const o = v.bands[0].tick(v.held);
    // The narrower, the less gets through.
    return m.lerp(o[0], o[1] * @sqrt(q) * 1.6, m.clamp(p.morph * 2, 0, 1)) * 0.9;
}
fn dust(v: *Macro, p: *const Params, hz: f32, rate: f32, slow: bool) f32 {
    const density = 2 * @exp2(10 * p.timbre);
    const q = 4 * @exp2(6 * p.morph);
    if (slow) for (v.bands[0..3], 0..) |*b, i| b.set(hz * m.semitones(v.weights[i] * 24 * p.harmonics), q, rate);
    var x: f32 = 0;
    if (m.unit(&v.seed) < density / rate) {
        x = v.noise();
        // Each grain falls on one of three stones, and that one is another afterwards.
        v.clock = @floor(m.unit(&v.seed) * 2.999);
        v.weights[@intFromFloat(v.clock)] = v.noise();
    }
    var y: f32 = 0;
    for (v.bands[0..3], 0..) |*b, i| y += b.tick(if (m.fl(i) == v.clock) x else 0)[1];
    // A grain gives the same loudness into any width, and many are no louder than few.
    return m.tanh(y * 0.4 * rate * @sqrt(q / (hz * @max(30, density))));
}
fn chaos(v: *Macro, p: *const Params, dt: f32) f32 {
    // So many values in a cycle, each made from the one before by a line that every
    // schoolbook has. Turned up, it takes two rounds to come back, then four, then
    // all of them.
    const many = 1 + @floor(p.harmonics * 7.99);
    const step = dt * many;
    v.clock += @min(1, step);
    if (v.clock >= 1) {
        v.clock -= 1;
        v.held = v.next_value;
        const r = 3.1 + 0.89 * p.timbre;
        v.next_value = m.clamp(r * v.held * (1 - v.held), 0.001, 0.999);
        // The middle of a round leans on the note, so that it keeps a pitch.
        v.phases[1] += 1;
        if (v.phases[1] >= many) {
            v.phases[1] = 0;
            v.next_value = m.lerp(v.next_value, 0.4, 0.15);
        }
    }
    const t = m.clamp(v.clock / @max(0.03, p.morph), 0, 1);
    const x = m.lerp(v.held, v.next_value, t * t * (3 - 2 * t));
    return v.halved(3 * (x - 0.6));
}
fn binary(v: *Macro, p: *const Params, dt: f32) f32 {
    var sum: f32 = 0;
    const which: u32 = @intFromFloat(p.harmonics * 7.99);
    const k: u32 = @intFromFloat(p.timbre * 15.99);
    for (0..4) |_| {
        const c: u32 = @intFromFloat(@min(255, v.phases[0] * 256));
        const y: u32 = switch (which) {
            0 => c ^ (c *% (k + 2)),
            1 => c & (c *% (k + 2)),
            2 => c | (c *% (k + 1)),
            3 => c ^ (c >> 1) ^ (k * 8),
            4 => (c *% (k + 1)) ^ (c >> 3),
            5 => (c & (k * 17)) ^ (c << 1),
            6 => (c *% c >> 5) ^ (k * 5),
            else => @bitReverse(@as(u8, @truncate(c))) ^ @as(u8, @truncate(k * 16)),
        } & 255;
        sum += m.fl(y) / 127.5 - 1;
        go(&v.phases[0], dt / 4);
    }
    // MORPH rounds it off.
    v.low += (sum / 4 - v.low) * (1 - 0.9 * @sqrt(p.morph));
    return v.low;
}
fn pluck(v: *Macro, p: *const Params, hz: f32, velocity: f32, rate: f32) void {
    const n: usize = @intFromFloat(m.clamp(rate / hz, 4, longest - 4));
    const bright = 0.05 + 0.95 * m.clamp(p.timbre * (0.6 + 0.4 * velocity), 0, 1);
    var x: f32 = 0;
    for (0..n) |i| {
        x += (v.noise() - x) * bright;
        v.line[(v.head + longest - n + i) % longest] = velocity * x * 0.9 / @sqrt(bright);
    }
    v.low = 0;
    v.pass = 0;
    v.pass_in = 0;
    v.clock = 1;
}
fn string(v: *Macro, p: *const Params, hz: f32, rate: f32) f32 {
    if (v.clock == 0) return 0;
    const period = m.clamp(rate / hz, 4, longest - 8);
    // The filter in the loop and the one that pulls the tones apart make it longer.
    const soft = 0.5 * (1 - p.morph);
    const stiff = -0.55 * p.harmonics * p.harmonics;
    const w = m.tau / period;
    const filter = std.math.atan2(soft * @sin(w), 1 - soft * (1 - @cos(w))) / w;
    const apart = 1 + (2 / w) * std.math.atan2(-stiff * @sin(w), 1 + stiff * @cos(w));
    const back = @max(1, period - filter - apart);
    const whole: usize = @intFromFloat(back);
    const t = back - m.fl(whole);
    const a = v.line[(v.head + longest - whole) % longest];
    const b = v.line[(v.head + longest - whole - 1) % longest];
    const x = m.lerp(a, b, t);
    const y = (1 - soft) * x + soft * v.low;
    v.low = x;
    // An allpass, late by one frame and more for low tones than for high ones.
    const z = stiff * y + v.pass_in - stiff * v.pass;
    v.pass_in = y;
    v.pass = z;
    v.line[v.head] = z * @exp(-6.9078 * period / (rate * @max(0.02, p.decay * 2)));
    v.head = (v.head + 1) % longest;
    return x;
}
fn bell(v: *Macro, p: *const Params, hz: f32, rate: f32, slow: bool) Pair {
    if (slow) {
        // MORPH goes from a string over a bar and a bell to a plate.
        const x = m.clamp(p.morph, 0, 1) * (bodies.len - 1);
        const k: usize = @intFromFloat(@min(bodies.len - 2, @floor(x)));
        var c: [modes]f32 = undefined;
        var s: [modes]f32 = undefined;
        var left: [modes]f32 = undefined;
        var right: [modes]f32 = undefined;
        for (0..modes) |i| {
            const ratio = m.lerp(bodies[k][i], bodies[k + 1][i], x - m.fl(k));
            const f = hz * ratio;
            const fall = @exp(-6.9078 / (rate * @max(0.01, p.decay * 2 / (1 + (0.6 - 0.45 * p.timbre) * @max(0, ratio - 1)))));
            c[i] = fall * @cos(m.tau * f / rate);
            s[i] = fall * @sin(m.tau * f / rate);
            const heard: f32 = if (f > 0.45 * rate) 0 else 1;
            const sides = m.pan(p.spread * @as(f32, if (i % 2 == 0) -0.7 else 0.7)) * m.both(heard);
            left[i] = sides[0];
            right[i] = sides[1];
        }
        v.turn_re = c;
        v.turn_im = s;
        v.sides = .{ left, right };
    }
    const re = v.re * v.turn_re - v.im * v.turn_im;
    v.im = v.re * v.turn_im + v.im * v.turn_re;
    v.re = re;
    return .{ @reduce(.Add, v.im * v.sides[0]), @reduce(.Add, v.im * v.sides[1]) };
}
/// How loud something is that dies away within so many seconds.
fn fading(v: *const Macro, seconds: f32, rate: f32) f32 {
    return @exp(-6.9078 * v.age / (rate * @max(0.003, seconds)));
}
fn kick(v: *Macro, p: *const Params, hz: f32, rate: f32) f32 {
    if (v.level == 0) return 0;
    // Two octaves lower than the key, so that it is a kick in the middle of them.
    const fall = v.fading(0.03 + 0.25 * p.harmonics, rate);
    const step = hz * 0.25 * @exp2(4.5 * p.timbre * fall) / rate;
    go(&v.phases[0], step);
    const click = v.noise() * v.fading(0.012, rate) * 0.5;
    const body = @sin(m.tau * v.phases[0]) * v.fading(p.decay, rate);
    const drive = 1 + 6 * p.morph * p.morph;
    // It begins at zero, but only just.
    const start = @min(1, v.age / (0.0006 * rate));
    return v.level * start * (m.tanh(body * drive) / m.tanh(drive) + click * p.timbre);
}
fn snare(v: *Macro, p: *const Params, hz: f32, rate: f32, slow: bool) f32 {
    if (v.level == 0) return 0;
    if (slow) v.bands[0].set(@min(9000, hz * 8), 0.7, rate);
    const bend = 1 + 0.6 * v.fading(0.04, rate);
    go(&v.phases[0], 0.7 * hz * bend / rate);
    go(&v.phases[1], 0.7 * hz * bend * (1.3 + 0.8 * p.harmonics) / rate);
    const skin = (@sin(m.tau * v.phases[0]) + 0.7 * @sin(m.tau * v.phases[1])) * v.fading(p.decay * 0.5, rate);
    const o = v.bands[0].tick(v.noise());
    const wires = (o[2] + 0.7 * o[1]) * v.fading(p.decay * (0.25 + 1.2 * p.morph), rate);
    return v.level * @min(1, v.age / (0.0004 * rate)) * (skin * (1 - p.timbre) * 0.9 + wires * (0.25 + p.timbre) * 1.1);
}
const metal = [6]f32{ 1, 1.304, 1.466, 1.787, 1.932, 2.536 };
fn hat(v: *Macro, p: *const Params, hz: f32, rate: f32, slow: bool) f32 {
    if (v.level == 0) return 0;
    if (slow) {
        v.bands[0].set(3500 * @exp2(1.7 * p.timbre), 0.9, rate);
        v.bands[1].set(3500 * @exp2(1.7 * p.timbre), 0.6, rate);
    }
    var x: f32 = 0;
    for (metal, v.phases[0..6]) |r, *phase| {
        const step = @min(0.45, hz * 1.6 * (1 + (r - 1) * (0.3 + 1.4 * p.harmonics)) / rate);
        x += pulse(phase.*, 0.5, step);
        go(phase, step);
    }
    const y = m.lerp(x / 3, v.noise(), p.morph);
    const high = v.bands[1].tick(v.bands[0].tick(y)[2])[2];
    return v.level * high * v.fading(p.decay * 0.6, rate) * @min(1, v.age / (0.0004 * rate)) * 1.4;
}
