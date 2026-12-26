//! Bullfrog: a skin over a shell, by the tones that a round skin has. Where it is
//! hit decides which of them sound, how hard and heavy the beater is how high they
//! reach. A hard hit stretches the skin, so that the pitch begins higher and falls.
//! The air in a kettle pulls the tones towards a clear pitch, as on timpani, and
//! wires below the skin rattle with it.
const std = @import("std");
const Control = @import("control.zig");
const share = Control.share;
const w = @import("tones.zig");
const Self = @This();

pub const Parameters = struct {
    pitch: f64 = 120,
    hard: f64 = 0.5,
    weight: f64 = 0.5,
    place: f64 = 0.3,
    ring: f64 = 0.6,
    damp: f64 = 0.45,
    bend: f64 = 0.3,
    kettle: f64 = 0,
    shell: f64 = 0.2,
    wires: f64 = 0,
    tight: f64 = 0.5,
    spread: f64 = 0.4,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    .{ .field = "pitch", .name = "PITCH HZ", .min = 30, .max = 1000, .initial = 120, .per = 1, .log = true },
    share("hard", "HARD", 50),
    share("weight", "WEIGHT", 50),
    share("place", "PLACE", 30),
    .{ .field = "ring", .name = "RING MS", .min = 30, .max = 8000, .initial = 600, .per = 1000, .log = true },
    share("damp", "DAMP", 45),
    share("bend", "BEND", 30),
    share("kettle", "KETTLE", 0),
    share("shell", "SHELL", 20),
    share("wires", "WIRES", 0),
    share("tight", "TIGHT", 50),
    share("spread", "SPREAD", 40),
    share("level", "LEVEL", 80),
};

/// How many lines through the middle a tone has, and where its Bessel function is
/// zero at the rim.
const Tone = struct { u8, f32 };
const skin = [_]Tone{
    .{ 0, 2.4048 },  .{ 1, 3.8317 },  .{ 2, 5.1356 },  .{ 0, 5.5201 },  .{ 3, 6.3802 },  .{ 1, 7.0156 },  .{ 4, 7.5883 },
    .{ 2, 8.4172 },  .{ 0, 8.6537 },  .{ 5, 8.7715 },  .{ 3, 9.7610 },  .{ 6, 9.9361 },  .{ 1, 10.1735 }, .{ 4, 11.0647 },
    .{ 7, 11.0864 }, .{ 2, 11.6198 }, .{ 0, 11.7915 }, .{ 8, 12.2251 }, .{ 5, 12.3386 }, .{ 3, 13.0152 }, .{ 1, 13.3237 },
};
const n = 24;
/// How often the pitch follows the skin.
const pace = 16;

parameters: Parameters = .{},
rate: f32 = 48000,
tones: w.Tones(n) = .{},
push: w.Push = .{},
turn: u8 = 0,
/// How loud the skin is below, for the wires, and how far they fly.
near: f32 = 0,
fly: f32 = 0,
bands: [2][2]w.Band = @splat(@splat(.{})),
seed: u32 = 0x2f6e2b1,
playing: bool = false,

/// The Bessel function of the first kind, from its integral.
pub fn bessel(m: u8, x: f32) f32 {
    var sum: f32 = 0;
    const steps = 32;
    for (0..steps) |i| {
        const t = std.math.pi * (@as(f32, @floatFromInt(i)) + 0.5) / steps;
        sum += @cos(@as(f32, @floatFromInt(m)) * t - x * @sin(t));
    }
    return sum / steps;
}
/// How high a tone lies above the pitch. In a kettle the ones without a circle
/// stand almost like the tones of a string from the second on.
pub fn ratio(k: usize, kettle: f32) f32 {
    const m, const zero = skin[k];
    const free = zero / skin[0][1];
    const lines: f32 = @floatFromInt(m);
    const bound = if (zero < 12.3 and first(k)) (if (m == 0) 0.81 else 1 + 0.485 * (lines - 1)) else free / 1.594 * 0.95;
    return @exp((1 - kettle) * @log(free) + kettle * @log(bound));
}
fn first(k: usize) bool {
    for (skin[0..k]) |t| if (t[0] == skin[k][0]) return false;
    return true;
}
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
fn shape(s: *Self) void {
    const p = &s.parameters;
    const pitch: f32 = @floatCast(std.math.clamp(p.pitch, 20, 2000));
    const kettle = part(p.kettle);
    const place = 0.92 * part(p.place);
    const ring: f32 = @floatCast(std.math.clamp(p.ring, 0.02, 10));
    const angle = 0.35 + 0.5 * part(p.spread);
    var hit: [n]f32 = @splat(0);
    var l: [n]f32 = @splat(0);
    var r: [n]f32 = @splat(0);
    for (skin, 0..) |tone, k| {
        const m, const zero = tone;
        const lines: f32 = @floatFromInt(m);
        const high = ratio(k, kettle);
        const hz = pitch * high;
        s.tones.speed[k] = std.math.tau * hz / s.rate;
        // Without a line through the middle the whole skin pumps air and is soon
        // tired, in a kettle even sooner.
        const pumps: f32 = if (m == 0) 1 - 0.8 * kettle else 1;
        const time = ring * pumps / (1 + 5 * part(p.damp) * part(p.damp) * @max(0, high - 1));
        s.tones.keep[k] = w.left(time, s.rate);
        if (hz > 0.45 * s.rate) continue;
        const norm = @abs(bessel(m + 1, zero));
        hit[k] = bessel(m, zero * place) / norm * @as(f32, if (m == 0) 1 else 1.414);
        // High tones cancel out in front of the skin.
        const out = 1 / (1 + 0.25 * lines);
        l[k] = out * @cos(lines * angle);
        r[k] = out * @cos(lines * angle * (1 - 1.6 * part(p.spread)));
    }
    // The wood is heard more, the nearer to the rim it is hit.
    const wood = part(p.shell) * (0.35 + 0.65 * part(p.place));
    for (skin.len..n, [_]f32{ 1, 1.83, 3.1 }, [_]f32{ 1, 0.8, 0.6 }) |k, high, loud| {
        s.tones.speed[k] = std.math.tau * @min((170 + 2.1 * pitch) * high, 0.4 * s.rate) / s.rate;
        s.tones.keep[k] = w.left(0.09 / high, s.rate);
        hit[k] = 1;
        l[k] = 1.1 * loud * wood;
        r[k] = 1.1 * loud * wood;
    }
    s.tones.hit = hit;
    s.tones.left = l;
    s.tones.right = r;
    s.tones.bend(1);
    const tight = part(p.tight);
    for (&s.bands, 0..) |*side, i| {
        const off = 1 + 0.06 * @as(f32, @floatFromInt(i)) * part(p.spread);
        side[0].set((1500 + 1600 * tight) * off, 0.8, s.rate);
        side[1].set((4200 + 3600 * tight) * off, 0.7, s.rate);
    }
}
pub fn trigger(s: *Self, velocity: f64) void {
    const p = &s.parameters;
    const strength: f32 = @floatCast(std.math.clamp(velocity, 0, 1));
    // From 8 thousandths of a second for a soft mallet to 0.3 for a hard stick, and
    // shorter the harder it comes.
    const time = 0.008 * std.math.pow(f32, 0.04, part(p.hard)) * (0.6 + 0.8 * part(p.weight)) * (1.35 - 0.5 * strength);
    s.push.start(time * s.rate, strength * (0.35 + 0.65 * part(p.weight)));
    s.playing = true;
}
pub fn next(s: *Self) [2]f64 {
    if (!s.playing) return @splat(0);
    const p = &s.parameters;
    if (s.turn == 0) {
        const has = s.tones.energy();
        s.tones.bend(@sqrt(1 + 0.5 * part(p.bend) * @min(has, 6)));
        if (has < 0.0000001 and s.push.over() and s.fly < 0.00003) {
            s.tones.quiet();
            s.playing = false;
        }
    }
    s.turn = (s.turn + 1) % pace;
    s.tones.tick(s.push.next());
    var out = s.tones.heard();
    const wires = part(p.wires);
    if (wires > 0) {
        // They are thrown up by the skin, land again, and rub on it as they do.
        const tight = part(p.tight);
        s.near = @max(@abs(out[0] + out[1]) * 0.5, s.near * w.left(0.03, s.rate));
        const lifts = @max(0, s.near - 0.05 * tight);
        s.fly = @max(lifts, s.fly * w.left(0.32 - 0.27 * tight, s.rate));
        for (&out, &s.bands) |*o, *side| {
            const x = w.noise(&s.seed) * @min(1.5, s.fly);
            o.* += 1.5 * wires * (side[0].next(x) + 1.3 * side[1].next(x));
        }
    } else s.fly = 0;
    const level: f32 = @floatCast(p.level);
    return .{ level * out[0], level * out[1] };
}
pub fn reset(s: *Self) void {
    s.tones.quiet();
    s.push = .{};
    s.turn = 0;
    s.near = 0;
    s.fly = 0;
    for (&s.bands) |*side| for (side) |*b| {
        b.a = 0;
        b.b = 0;
    };
    s.seed = 0x2f6e2b1;
    s.playing = false;
}
pub fn isActive(s: *const Self) bool {
    return s.playing;
}
