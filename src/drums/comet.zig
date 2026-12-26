//! Comet: cymbals and gongs. Thin metal has very many tones, and when it is hit
//! hard they do not stay by themselves: the wide swing of the low ones stretches
//! the metal and passes what they have on to higher ones. That is why a crash gets
//! brighter after it was hit, and why a soft hit does not. Here pairs of tones are
//! turned into each other by as much as the metal swings, which never adds to them.
const std = @import("std");
const Control = @import("control.zig");
const share = Control.share;
const w = @import("tones.zig");
const Self = @This();

pub const Metal = enum(i32) { cymbal, gong, tamtam, plate };
pub const Parameters = struct {
    metal: Metal = .cymbal,
    pitch: f64 = 320,
    hard: f64 = 0.7,
    place: f64 = 0.7,
    ring: f64 = 6,
    damp: f64 = 0.45,
    wash: f64 = 0.5,
    glide: f64 = 0,
    sizzle: f64 = 0,
    spread: f64 = 0.5,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    .{ .field = "metal", .name = "METAL", .labels = &.{ "Cymbal", "Gong", "Tam-tam", "Plate" }, .initial = 0 },
    .{ .field = "pitch", .name = "PITCH HZ", .min = 30, .max = 2000, .initial = 320, .per = 1, .log = true },
    share("hard", "HARD", 70),
    share("place", "PLACE", 70),
    .{ .field = "ring", .name = "RING MS", .min = 50, .max = 40000, .initial = 6000, .per = 1000, .log = true },
    share("damp", "DAMP", 45),
    share("wash", "WASH", 50),
    .{ .field = "glide", .name = "GLIDE", .min = -100, .max = 100, .initial = 0 },
    share("sizzle", "SIZZLE", 0),
    share("spread", "SPREAD", 50),
    share("level", "LEVEL", 80),
};
const n = 64;
/// The tones whose swing stretches the metal.
const low = 10;
const pace = 16;

parameters: Parameters = .{},
rate: f32 = 48000,
tones: w.Tones(n) = .{},
push: w.Push = .{},
turn: u8 = 0,
/// How far apart the pairs are at the moment.
far: u8 = 0,
couple: w.Tones(n).V = @splat(0),
/// The rivets: how far the metal swings below them, and one that has just hit it.
swing: f32 = 0,
tick: [2]f32 = @splat(0),
bands: [2]w.Band = @splat(.{}),
seed: u32 = 0x71c33d,
playing: bool = false,

pub fn prepare(s: *Self, rate: f64) void {
    s.rate = if (rate > 0) @floatCast(rate) else 48000;
    s.shape();
    s.reset();
}
pub fn setParameters(s: *Self, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
fn part(x: f64) f32 {
    return @floatCast(std.math.clamp(x, 0, 1));
}
/// How high the tones lie above the lowest one.
pub fn ratio(metal: Metal, k: usize) f32 {
    if (k == 0) return 1;
    const x: f32 = @floatFromInt(k);
    const by, const over, const loose = @as([3]f32, switch (metal) {
        .cymbal => .{ 3.2, 1.35, 0.35 },
        .gong => .{ 2.1, 1.12, 0.12 },
        .tamtam => .{ 3.4, 1.25, 0.5 },
        .plate => .{ 1.7, 1.3, 0.05 },
    });
    // Real metal is never even.
    const at = x + loose * (w.fixed(k + 7) - 0.5);
    return std.math.pow(f32, 1 + at / by, over);
}
fn shape(s: *Self) void {
    const p = &s.parameters;
    const pitch: f32 = @floatCast(std.math.clamp(p.pitch, 20, 4000));
    const ring: f32 = @floatCast(std.math.clamp(p.ring, 0.03, 60));
    const place = part(p.place);
    var hit: [n]f32 = @splat(0);
    var l: [n]f32 = @splat(0);
    var r: [n]f32 = @splat(0);
    var couple: [n]f32 = @splat(0);
    for (0..n) |k| {
        const high = ratio(p.metal, k);
        const hz = pitch * high;
        s.tones.speed[k] = std.math.tau * @min(hz, 0.47 * s.rate) / s.rate;
        s.tones.keep[k] = w.left(@max(0.02, ring * std.math.pow(f32, high, -1.4 * part(p.damp))), s.rate);
        // What has no room stays silent, and passes nothing on.
        if (hz > 0.46 * s.rate) {
            s.tones.keep[k] = 0;
            continue;
        }
        const sign: f32 = if (w.fixed(3 * k + 1) < 0.5) -1 else 1;
        const some = 0.3 + 0.7 * @abs(@sin(@as(f32, @floatFromInt(k)) * (0.4 + 2.3 * place) + 6 * w.fixed(k)));
        // At the edge the low ones swing, on the bell only a few that ring clearly.
        const bell: f32 = if (k % 5 == 3) 1.5 else 0.25;
        const edge = @min(1.4, 0.7 + 1.4 / high);
        hit[k] = sign * some * ((1 - place) * bell + place * edge) * @as(f32, if (p.metal == .gong and k < 4) 2 else 1);
        const loud = std.math.pow(f32, high, if (p.metal == .cymbal) 0.4 else 0) * 0.3;
        const aside = part(p.spread) * (2 * w.fixed(11 * k + 5) - 1);
        l[k] = loud * @min(1, 1 - aside);
        r[k] = loud * @min(1, 1 + aside);
        // Neighbours with room above them are bound to each other, each pair a
        // little differently.
        couple[k] = (0.4 + 0.6 * w.fixed(17 * k + 3)) * @as(f32, if (w.fixed(5 * k + 9) < 0.5) -1 else 1);
    }
    s.tones.hit = hit;
    s.tones.left = l;
    s.tones.right = r;
    s.couple = couple;
    s.tones.bend(1);
    for (&s.bands, 0..) |*b, i| b.set(7200 + 900 * @as(f32, @floatFromInt(i)) * part(p.spread), 0.7, s.rate);
}
pub fn trigger(s: *Self, velocity: f64) void {
    const p = &s.parameters;
    const strength: f32 = @floatCast(std.math.clamp(velocity, 0, 1));
    // From a big felt mallet to the tip of a stick.
    const time = 0.007 * std.math.pow(f32, 0.012, part(p.hard)) * (1.3 - 0.4 * strength);
    s.push.start(time * s.rate, strength);
    s.playing = true;
}
pub fn next(s: *Self) [2]f64 {
    if (!s.playing) return @splat(0);
    const p = &s.parameters;
    if (s.turn == 0) {
        const has = s.tones.energy();
        const glide: f32 = @floatCast(std.math.clamp(p.glide, -1, 1));
        s.tones.bend(@exp2(0.5 * glide * std.math.tanh(0.25 * has)));
        if (has < 0.0000001 and s.push.over()) {
            s.tones.quiet();
            s.playing = false;
        }
    }
    s.turn = (s.turn + 1) % pace;
    s.tones.tick(s.push.next());
    const wash = part(p.wash);
    if (wash > 0) {
        const im: [n]f32 = s.tones.im;
        var swing: f32 = 0;
        for (im[0..low]) |x| swing += x;
        // A big gong takes its time to open.
        const size = @min(1, @as(f32, @floatCast(p.pitch)) / 500);
        const half = @as(w.Tones(n).V, @splat(std.math.clamp(wash * wash * 0.25 * size * swing, -0.6, 0.6))) * s.couple;
        switch (s.far) {
            0 => s.tones.mix(1, half),
            1 => s.tones.mix(2, half),
            2 => s.tones.mix(4, half),
            3 => s.tones.mix(8, half),
            else => s.tones.mix(16, half),
        }
        s.far = (s.far + 1) % 5;
    }
    var out = s.tones.heard();
    const sizzle = part(p.sizzle);
    if (sizzle > 0) {
        s.swing = @max(@abs(out[0] + out[1]), s.swing * w.left(0.2, s.rate));
        const often = 900 * (0.3 + 0.7 * sizzle) / s.rate;
        for (&out, &s.bands, &s.tick) |*o, *b, *t| {
            if (w.chance(&s.seed) < often) t.* = @max(t.*, @min(1, s.swing) * w.chance(&s.seed));
            t.* *= w.left(0.012, s.rate);
            o.* += 1.6 * sizzle * b.next(w.noise(&s.seed) * t.*);
        }
    }
    const level: f32 = @floatCast(p.level);
    return .{ level * out[0], level * out[1] };
}
pub fn reset(s: *Self) void {
    s.tones.quiet();
    s.push = .{};
    s.turn = 0;
    s.far = 0;
    s.swing = 0;
    s.tick = @splat(0);
    for (&s.bands) |*b| {
        b.a = 0;
        b.b = 0;
    }
    s.seed = 0x71c33d;
    s.playing = false;
}
pub fn isActive(s: *const Self) bool {
    return s.playing;
}
