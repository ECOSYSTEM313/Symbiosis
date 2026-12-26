//! Driftwood: things that ring when they are struck, or sing when they are
//! bowed. A body is a set of tones, each of which swings and dies away by
//! itself. A mallet is a weight with a soft tip that really bounces off it, so
//! a harder key gives a brighter sound and not only a louder one. A bow holds
//! on and slips. A pickup hears the end of the body from close by, as in an
//! electric piano, where the sound bends the further the end swings.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Modal = @This();

pub const most = 12;
pub const Body = enum { wood, metal, tine, reed, tube, plate, bowl, string };
pub const body_names = [_][]const u8{ "Wood bar", "Metal bar", "Tine", "Reed", "Tube", "Plate", "Bowl", "String" };
pub const With = enum { mallet, bow };
pub const Pickup = enum { air, magnet, plate };
pub const Params = struct {
    body: Body = .wood,
    with: With = .mallet,
    /// From wool to steel, or from a light bow to a heavy one, 0 to 1.
    hard: f32 = 0.5,
    /// How heavy the mallet is, or how fast the bow moves.
    weight: f32 = 0.5,
    /// From the end of the body to its middle.
    place: f32 = 0.3,
    /// Seconds until the lowest tone is a thousandth of what it was, at middle C.
    ring: f32 = 1.5,
    /// How much sooner the high tones are gone.
    damp: f32 = 0.5,
    /// Every tone twice, a little apart, so that it beats.
    split: f32 = 0,
    /// Seconds until a key that is let go is silent. Nothing for never.
    release: f32 = 0.2,
    pickup: Pickup = .air,
    /// How near the pickup is, 0 to 1, and how far beside the middle.
    near: f32 = 0.5,
    aside: f32 = 0.3,
    spread: f32 = 0.3,
};

/// The tones of a body as shares of the lowest one, how loud each of them can
/// get, and how long the body rings beside the others.
const Table = struct { ratio: [most]f32, weight: [most]f32, count: u8, ring: f32, free: bool };
fn table(b: Body) Table {
    const none: [most]f32 = @splat(0);
    var t = Table{ .ratio = none, .weight = none, .count = most, .ring = 1, .free = true };
    switch (b) {
        // A bar whose underside is cut so that the second tone is two octaves
        // up, as in a marimba.
        .wood => fill(&t, &.{ 1, 3.98, 9.9, 17.6, 26.2 }, &.{ 1, 0.6, 0.35, 0.2, 0.1 }, 0.5),
        // A bar of even thickness with both ends free.
        .metal => fill(&t, &.{ 1, 2.756, 5.404, 8.933, 13.34, 18.64, 24.81 }, &.{ 1, 0.8, 0.6, 0.45, 0.3, 0.2, 0.15 }, 2),
        // Bars that are held at one end. A tine has a heavy bar for a twin.
        .tine => {
            fill(&t, &.{ 1, 6.267, 17.55, 34.39 }, &.{ 1, 0.28, 0.12, 0.05 }, 2.5);
            t.free = false;
        },
        .reed => {
            fill(&t, &.{ 1, 6.9, 19.2 }, &.{ 1, 0.16, 0.05 }, 1.2);
            t.free = false;
        },
        // What is heard as the note of a bell tube lies between its tones.
        .tube => fill(&t, &.{ 0.5, 1, 1.49, 2.01, 2.59, 3.24, 3.93, 5.4 }, &.{ 0.12, 0.7, 1, 1, 0.7, 0.5, 0.35, 0.2 }, 2.5),
        .plate => fill(&t, &.{ 1, 1.52, 1.94, 2.44, 2.83, 3.31, 4.08, 4.6, 5.35, 6.12, 7.3, 8.61 }, &.{ 1, 0.9, 0.8, 0.8, 0.7, 0.7, 0.6, 0.5, 0.5, 0.4, 0.3, 0.3 }, 1.6),
        .bowl => fill(&t, &.{ 1, 2.71, 5.03, 7.95, 11.39, 15.3 }, &.{ 1, 0.7, 0.45, 0.3, 0.2, 0.1 }, 4),
        .string => for (0..most) |i| {
            const n = m.fl(i + 1);
            t.ratio[i] = n * @sqrt(1 + 0.0006 * n * n);
            t.weight[i] = 1;
        },
    }
    return t;
}
fn fill(t: *Table, ratio: []const f32, weight: []const f32, ring: f32) void {
    @memcpy(t.ratio[0..ratio.len], ratio);
    @memcpy(t.weight[0..weight.len], weight);
    t.count = @intCast(ratio.len);
    t.ring = ring;
}
/// How far a tone moves at a place of the body, from its end, at 0, to its
/// middle, at 1.
fn shape(t: *const Table, k: usize, place: f32) f32 {
    const n = m.fl(k + 1);
    // An end that is free moves most, an end that is held not at all.
    if (!t.free) return t.weight[k] * @cos(std.math.pi * (n - 0.5) * place * 0.6);
    if (t.count == most and t.weight[most - 1] == 1) return @sin(std.math.pi * n * (0.02 + 0.48 * place));
    return t.weight[k] * @cos(std.math.pi * (n + 0.5) * 0.5 * place);
}

/// One swinging tone: how fast it is, and how fast in the next quarter turn.
const Tone = struct { re: f32 = 0, im: f32 = 0 };

tones: [2][most]Tone = @splat(@splat(.{})),
turn: [2][most]Tone = @splat(@splat(.{})),
/// What swings by itself, where the mallet lies on it, and where it is heard.
touch: [most]f32 = @splat(0),
end: [most]f32 = @splat(0),
/// One over the turns per frame, from speed to distance.
far: [most]f32 = @splat(0),
left: [most]f32 = @splat(0),
count: u8 = 0,
/// What the coefficients were made for.
known: f32 = 0,
made: ?Params = null,
down: bool = false,
rate: f32 = 0,
/// The mallet: where it is, how fast, how stiff its tip, how much one frame of a
/// push does to it. Lengths are in what a full stroke travels in a frame.
place: f32 = 0,
speed: f32 = 0,
stiff: f32 = 0,
/// How deep a tip was that stops at the speed it came with.
deep: f32 = 1,
came: f32 = 1,
heavy: f32 = 0,
flying: bool = false,
frames: u32 = 0,
/// How strong the bow is pressed, and what it slipped by last.
press: f32 = 0,
swing: f32 = 0,
takes: f32 = 1,
slip: f32 = 0,
strength: f32 = 0,
awake: bool = false,
low: f32 = 0,
seed: u32 = 0x2f6e2b1,
grain: f32 = 0,

/// What the body weighs for the mallet and the bow. More tones than one share it.
const bodily = 0.12;

/// The coefficients for a pitch. Cheap enough for every block, and only done
/// when something has moved.
pub fn tune(v: *Modal, p: *const Params, hz: f32, rate: f32) void {
    if (v.made) |*was| if (v.known == hz and v.rate == rate and std.meta.eql(was.*, p.*)) return;
    v.made = p.*;
    v.known = hz;
    v.rate = rate;
    const t = table(p.body);
    // High notes are over sooner, as they are on every bar.
    const ring = @max(0.01, p.ring * t.ring * std.math.pow(f32, 261.6 / m.clamp(hz, 20, 8000), 0.55));
    v.count = 0;
    var sum: f32 = 0;
    // A bow holds the body back a little in every turn, the more the harder it is
    // pressed. A player would reach further up, and so does this.
    // A long string shares the bow among more tones than a short one.
    v.takes = if (p.body == .string) m.clamp(1.1 * std.math.pow(f32, 330 / hz, 0.8), 0.8, 6) else 1;
    const press = v.pressure(p, 0);
    const high = if (p.with == .bow and v.down and p.body != .string) 1 / (1 - 0.055 * press * press) else 1;
    for (0..t.count) |i| {
        const own = hz * t.ratio[i];
        if (own > 0.45 * rate or own < 8) continue;
        const k = v.count;
        v.count += 1;
        var time = ring / (1 + p.damp * p.damp * 6 * (t.ratio[i] - 1) * 0.5);
        if (!v.down and p.release > 0) time = 1 / (1 / time + 1 / @max(0.004, p.release));
        const fade = @exp(-6.9078 / (time * rate));
        for (0..2) |side| {
            const apart = 1 + p.split * 0.006 * @as(f32, if (side == 0) -1 else 1);
            const w = std.math.tau * own * apart * high / rate;
            v.turn[side][k] = .{ .re = fade * @cos(w), .im = fade * @sin(w) };
        }
        v.far[k] = rate / (std.math.tau * own);
        v.touch[k] = shape(&t, i, p.place);
        // The hair of a bow is wide. Short waves lie under it and cancel out. On a
        // string that is less so, and all of its tones pull the same way.
        if (p.with == .bow) v.touch[k] /= if (p.body == .string) t.ratio[i] else @max(1, t.ratio[i] * t.ratio[i]);
        // Heard from the end.
        v.end[k] = shape(&t, i, 0.05) * @as(f32, if (p.body == .string) 1.4 else 1);
        v.left[k] = if (i % 2 == 0) -p.spread else p.spread;
        sum += v.touch[k] * v.touch[k];
    }
    // A body with many tones is no lighter than one with few.
    const even = 1 / @sqrt(@max(0.25, sum));
    for (v.touch[0..v.count]) |*x| x.* *= even;
}
/// One tone of a body, for the panel.
pub const Line = struct { hz: f32, level: f32, time: f32 };
pub fn picture(p: *const Params, out: *[most]Line) usize {
    var v = Modal{};
    var q = p.*;
    q.with = .mallet;
    q.release = 0;
    v.tune(&q, 261.63, 48000);
    for (out[0..v.count], 0..) |*l, k| {
        const t = v.turn[0][k];
        const fade = @sqrt(t.re * t.re + t.im * t.im);
        l.* = .{ .hz = 48000 / (std.math.tau * v.far[k]), .level = @min(1, @abs(v.touch[k])), .time = -6.9078 / (@log(fade) * 48000) };
    }
    return v.count;
}
/// A key goes down, at a strength from 0 to 1.
pub fn strike(v: *Modal, p: *const Params, hz: f32, strength: f32, rate: f32) void {
    v.down = true;
    v.made = null;
    v.tune(p, hz, rate);
    v.awake = true;
    v.strength = m.clamp(strength, 0.02, 1);
    if (p.with == .bow) {
        v.flying = false;
        return;
    }
    // From 5 thousandths of a second for wool to 0.15 for steel, for a full
    // stroke on a middle C. A softer one takes longer, because the tip gets harder the deeper
    // it is pressed.
    const time = 0.005 * std.math.pow(f32, 0.03, p.hard) * std.math.pow(f32, 261.6 / m.clamp(hz, 40, 4000), 0.6);
    const frames_long = @max(5, time * rate);
    v.heavy = 0.25 * std.math.pow(f32, 12, p.weight);
    v.deep = frames_long / 2.9;
    v.stiff = v.heavy * 1.75 / (v.deep * v.deep);
    v.came = v.strength;
    v.speed = v.strength;
    v.place = v.where() - 0.0001;
    v.flying = true;
    v.frames = 0;
}
pub fn release(v: *Modal) void {
    if (!v.down) return;
    v.down = false;
    v.made = null;
}
/// Where the body is under the mallet.
fn where(v: *const Modal) f32 {
    var x: f32 = 0;
    for (v.touch[0..v.count], v.far[0..v.count], v.tones[0][0..v.count], v.tones[1][0..v.count]) |touch, far, a, b| x += touch * far * (a.im + b.im) * 0.5;
    return x;
}
fn moving(v: *const Modal) f32 {
    var x: f32 = 0;
    for (v.touch[0..v.count], v.tones[0][0..v.count], v.tones[1][0..v.count]) |touch, a, b| x += touch * (a.re + b.re) * 0.5;
    return x;
}
/// How strong a bow holds that slips by so much, up to 1, and how fast that
/// changes: it holds most just before it lets go. Something of it stays however
/// fast it slips.
fn rub(slip: f32) [2]f32 {
    const e = @exp(0.5 - 0.5 * slip * slip);
    const under = 1 + slip * slip;
    return .{ 0.75 * slip * e + 0.5 * slip / under, 0.75 * e * (1 - slip * slip) + 0.5 * (1 - slip * slip) / (under * under) };
}

/// How hard the bow is pressed, as a share of what stops the body.
fn pressure(v: *const Modal, p: *const Params, bright: f32) f32 {
    return v.takes * (0.3 + 0.5 * m.clamp(p.hard + 0.5 * bright, 0, 1));
}

pub fn tick(v: *Modal, p: *const Params, hz: f32, bright: f32, rate: f32) Pair {
    if (!v.awake) return @splat(0);
    v.tune(p, hz, rate);
    const n = v.count;
    var push: f32 = 0;
    if (v.flying) {
        const inside = v.place - v.where();
        if (inside > 0) {
            // A tip of felt: it pushes back more than it is pressed, and gives
            // less on the way out than it took on the way in.
            const share = inside / v.deep;
            const spring = v.stiff * v.deep * share * share * @sqrt(share);
            const hold = 1 + 0.35 * (v.speed - v.moving()) / v.came;
            push = @max(0, spring * hold);
            // It cannot take more than would stop it dead.
            push = @min(push, v.heavy * (@abs(v.speed) + v.came));
        } else if (v.frames > 2 and v.speed <= v.moving()) v.flying = false;
        v.speed -= push / v.heavy;
        v.place += v.speed;
        v.frames += 1;
        if (v.frames > @as(u32, @intFromFloat(rate * 0.1))) v.flying = false;
    }
    if (p.with == .bow) {
        // The bow comes down and leaves within some hundredths of a second.
        const goal: f32 = if (v.down) v.strength else 0;
        v.press += (goal - v.press) * (1 - @exp(-1 / (0.03 * rate)));
        if (v.press > 0.001) {
            v.grain += (m.bipolar(&v.seed) - v.grain) * 0.2;
            const pace = (0.05 + 0.25 * p.weight) * (0.3 + 0.7 * v.strength) * (1 + 0.04 * v.grain);
            // Pressed too little, it only whistles on the surface. Pressed too
            // hard, it drags the body along. What lies between goes with how far
            // the body swings in a turn.
            // Until the body swings as fast as the bow moves it is pressed harder,
            // so that a note does not take seconds to begin.
            v.swing += (@abs(v.moving()) - v.swing) * (1 - @exp(-1 / (0.02 * rate)));
            const bite = 1 + 3 * m.clamp(1 - 2.5 * v.swing / pace, 0, 1);
            const force = v.pressure(p, bright) * bite * v.press * pace / (v.far[0] * bodily);
            const fine = 0.12 * pace;
            // What the body will do by itself, and how far one frame of the bow
            // moves it. The two are solved for together.
            const alone = (pace - v.moving()) / fine;
            var slip = v.slip;
            var give: f32 = 0;
            for (v.touch[0..n]) |x| give += x * x;
            give *= bodily * force / fine;
            for (0..6) |_| {
                const r = rub(slip);
                slip -= m.clamp((slip + give * r[0] - alone) / @max(0.3, 1 + give * r[1]), -2, 2);
            }
            v.slip = m.clamp(slip, -1000, 1000);
            push += force * rub(v.slip)[0];
        }
    }
    const kick = push * bodily;
    var speed: Pair = @splat(0);
    var out: f32 = 0;
    var swing: f32 = 0;
    var energy: f32 = 0;
    for (0..n) |k| {
        var both_re: f32 = 0;
        var both_im: f32 = 0;
        for (0..2) |side| {
            const s = &v.tones[side][k];
            const t = v.turn[side][k];
            const re = s.re + kick * v.touch[k];
            s.re = re * t.re - s.im * t.im;
            s.im = re * t.im + s.im * t.re;
            both_re += s.re;
            both_im += s.im;
        }
        const x = 0.5 * both_re * v.end[k];
        energy += both_re * both_re + both_im * both_im;
        out += x;
        swing += 0.5 * both_im * v.end[k] * v.far[k];
        speed += @as(Pair, .{ 1 - v.left[k], 1 + v.left[k] }) * @as(Pair, @splat(x));
    }
    if (energy < 1e-9 and !v.flying and v.press < 0.001 and !(p.with == .bow and v.down)) {
        v.awake = false;
        v.tones = @splat(@splat(.{}));
        v.press = 0;
        v.slip = 0;
        v.swing = 0;
    }
    const heard = switch (p.pickup) {
        .air => return @max(@as(Pair, @splat(-6)), @min(@as(Pair, @splat(6)), speed * @as(Pair, @splat(4)))),
        // The end swings across the pole of a magnet. The field is strongest in
        // the middle, and what is heard is how fast it changes.
        .magnet => blk: {
            const gap = 1.6 - 1.35 * p.near;
            const x = swing / (v.far[0] * 0.14) - p.aside * 1.2;
            const under = 1 + x * x / (gap * gap);
            break :blk -out * 2 * x / (gap * gap * under * under) * 6;
        },
        // A plate under tension beside the end. The nearer, the more it gives.
        .plate => blk: {
            const gap = 1.7 - 1.1 * p.near;
            const space = @max(0.25, gap - m.clamp(swing / (v.far[0] * 0.14), -4, 4) - p.aside * 0.3);
            break :blk out / (space * space) * 0.8;
        },
    };
    // What the coil and its cable leave of it.
    v.low += (heard - v.low) * (1 - @exp(-std.math.tau * 5500 / rate));
    return @splat(m.clamp(v.low, -4, 4));
}
