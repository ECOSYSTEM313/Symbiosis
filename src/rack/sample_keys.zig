//! Sample Keys: a keyboard that plays sounds of your own. Drop one in, and it is tuned,
//! trimmed and looped by listening to it; drop a folder, and every file finds its keys.
//! Each of sixteen voices reads its sound through a band-limited reader or one of the old
//! converters, and has a filter, two envelopes and a vibrato of its own. A key can play a
//! sound faster, as tape does, or leave its length, or also its vowels, as they are.
//! What sounds come from is in `sample_map.zig`. Sound can also come in through a jack.
const std = @import("std");
const fx = @import("fx");
const dsp = fx.dsp;
const sig = @import("signal.zig");
const Wolf = @import("drums").Wolf16;
const Module = @import("module.zig");
const Voices = @import("voices.zig");
pub const Map = @import("sample_map.zig");
const Zone = Map.Zone;
const Param = Module.Param;
const Pair = sig.Pair;
const both = sig.both;
const Keys = @This();
const tau: f32 = std.math.tau;

pub const Id = enum { voices, play, glide, tune, stretch, speed, formant, start, reverse, loop, fade, character, clock, filter, cutoff, reso, drive, f_env, f_keys, f_velocity, f_attack, f_decay, f_sustain, f_release, attack, decay, sustain, release, key_up, p_env, p_decay, lfo_hz, vibrato, wah, tremolo, velocity, layers, spread, press, bend, volume };
pub const count = std.enums.values(Id).len;
pub const Stretch = enum { tape, length, voice };
pub const Loop = enum { off, held, always, swing };
const Filter = enum { low24, low12, band, high, off };
const models = [_]Wolf.Model{ .clean, .studio, .variable, .rack, .punch, .beat, .early, .pocket, .home };
pub const params = blk: {
    const all = std.enums.EnumArray(Id, Param).init(.{
        .voices = .{ .name = "VOICES", .min = 1, .max = Voices.capacity, .initial = 16, .fixed = true },
        .play = dsp.choice("PLAY", &.{ "Poly", "Mono", "Legato" }, 0),
        .glide = .{ .name = "GLIDE", .max = 2000, .initial = 0 },
        .tune = dsp.tenths("TUNE", -240, 240, 0),
        .stretch = dsp.choice("STRETCH", &.{ "As tape", "Same length", "Same voice" }, 0),
        .speed = dsp.range("SPEED", 0, 400, 100),
        .formant = dsp.tenths("FORMANT", -120, 120, 0),
        .start = dsp.range("START", 0, 95, 0),
        .reverse = dsp.toggle("REVERSE", false),
        .loop = dsp.choice("LOOP", &.{ "Off", "Until key up", "Always", "To and fro" }, 2),
        .fade = dsp.knob("LOOP FADE", 12),
        .character = dsp.choice("CHARACTER", &.{ "Clean", "Studio 16", "Clocked 16", "Rack 12", "Punch 12", "Beat 12", "Early 8", "Pocket 8", "Home 8" }, 0),
        .clock = dsp.knob("CLOCK", 100),
        .filter = dsp.choice("FILTER", &.{ "Low 24", "Low 12", "Band", "High 12", "Off" }, 0),
        .cutoff = dsp.curved("CUTOFF", 30, 20000, 20000),
        .reso = dsp.knob("RESO", 8),
        .drive = dsp.knob("DRIVE", 0),
        .f_env = dsp.range("F ENV", -100, 100, 0),
        .f_keys = dsp.knob("F KEYS", 0),
        .f_velocity = dsp.knob("F TOUCH", 0),
        .f_attack = dsp.curved("F ATTACK", 1, 8000, 2),
        .f_decay = dsp.curved("F DECAY", 2, 12000, 900),
        .f_sustain = dsp.knob("F SUSTAIN", 30),
        .f_release = dsp.curved("F RELEASE", 2, 12000, 400),
        .attack = dsp.curved("ATTACK", 1, 8000, 1),
        .decay = dsp.curved("DECAY", 2, 12000, 1500),
        .sustain = dsp.knob("SUSTAIN", 100),
        .release = dsp.curved("RELEASE", 2, 12000, 180),
        .key_up = dsp.choice("KEY UP", &.{ "Ends it", "Plays on" }, 0),
        .p_env = dsp.tenths("BEND IN", -240, 240, 0),
        .p_decay = dsp.curved("BEND MS", 5, 4000, 80),
        .lfo_hz = .{ .name = "LFO HZ", .min = 5, .max = 2000, .initial = 520, .log = true, .digits = 2 },
        .vibrato = dsp.range("VIBRATO", 0, 100, 0),
        .wah = dsp.knob("WAH", 0),
        .tremolo = dsp.knob("TREMOLO", 0),
        .velocity = dsp.knob("TOUCH", 70),
        .layers = dsp.range("LAYER FADE", 0, 40, 0),
        .spread = dsp.knob("SPREAD", 15),
        .press = dsp.knob("PRESS", 30),
        .bend = dsp.range("BEND", 0, 24, 2),
        .volume = dsp.knob("VOLUME", 70),
    });
    break :blk all.values;
};

/// Times as the share of the way that one frame covers.
const Times = struct {
    attack: f32,
    decay: f32,
    sustain: f32,
    release: f32,
    fn init(ms: [3]f32, sustain: f32, rate: f32) Times {
        // The attack aims beyond its end, so that it arrives.
        return .{ .attack = way(1.46, ms[0], rate), .decay = way(4.6, ms[1], rate), .sustain = sustain, .release = way(5, ms[2], rate) };
    }
    fn way(reach: f32, ms: f32, rate: f32) f32 {
        return 1 - @exp(-reach / @max(1, ms * 0.001 * rate));
    }
};
const Envelope = struct {
    stage: enum { idle, attack, decay, release } = .idle,
    level: f32 = 0,
    fn next(e: *Envelope, t: *const Times) f32 {
        switch (e.stage) {
            .idle => {},
            .attack => {
                e.level += (1.3 - e.level) * t.attack;
                if (e.level >= 1) {
                    e.level = 1;
                    e.stage = .decay;
                }
            },
            .decay => e.level += (t.sustain - e.level) * t.decay,
            .release => {
                e.level -= e.level * t.release;
                if (e.level < 1e-4) e.* = .{};
            },
        }
        return e.level;
    }
};

/// What all players of a block share.
const Setup = struct {
    rate: f32,
    stretch: Stretch,
    /// Of the time that goes by in the sound, where its length does not follow the key.
    pace: f32,
    formant: f32,
    start: f32,
    back: bool,
    loop: Loop,
    fade: f32,
    converter: Wolf.Converter,
    layers: f32,
};
const Grain = struct {
    /// Where it reads, and how far it steps.
    at: f64 = 0,
    step: f64 = 0,
    /// How much of its life is over, and how much goes by in a frame.
    age: f32 = 2,
    each: f32 = 0,
};
/// One sound on its way through a voice.
const Player = struct {
    zone: ?*const Zone = null,
    at: f64 = 0,
    gain: Pair = both(0),
    back: bool = false,
    turned: bool = false,
    /// Frames until the next grain begins, and the middle of the last one.
    until: f32 = 0,
    last: f64 = 0,
    grains: [10]Grain = @splat(.{}),
    next: usize = 0,
    /// Rises over the first frames if the sound begins in its middle.
    rise: f32 = 1,

    fn begin(p: *Player, z: *const Zone, c: *const Setup, gain: f32, speed: f64, hz: f32) void {
        const long: f64 = @floatFromInt(z.to - z.from);
        const from: f64 = @floatFromInt(z.from);
        const skip = long * c.start;
        p.* = .{ .zone = z, .gain = Pair{ @min(1, 1 - z.pan), @min(1, 1 + z.pan) } * both(gain * dsp.linear(z.gain)), .back = c.back, .at = if (c.back) from + long - 1 - skip else from + skip, .rise = if (c.back or c.start > 0) 0 else 1 };
        if (c.stretch == .tape) return;
        // As if it had always gone on: the grains that would be sounding now.
        const s = p.shape(c, speed, hz);
        var n: f32 = 0;
        p.last = p.at;
        while (n * s.hop <= s.long / 2 and n < p.grains.len) : (n += 1) {
            const middle = p.at + n * s.hop * p.paceOf(c);
            p.sow(s, if (n == 0) middle else p.fit(c, middle, s), 0.5 - n * s.hop / s.long);
        }
        p.until = n * s.hop - s.long / 2;
    }
    const Shape = struct {
        /// Frames from grain to grain, and how long each one is.
        hop: f32,
        long: f32,
        step: f64,
        cycle: f32,
    };
    fn paceOf(p: *const Player, c: *const Setup) f64 {
        const x = @as(f64, c.pace) * p.zone.?.own.sample.rate / c.rate;
        return if (p.back) -x else x;
    }
    fn shape(p: *const Player, c: *const Setup, speed: f64, hz: f32) Shape {
        const z = p.zone.?;
        const cycle = std.math.clamp(z.cycle(), 8, z.own.sample.rate * 0.05);
        const wave = c.rate / @max(hz, 8);
        switch (c.stretch) {
            .tape => unreachable,
            .length => {
                // Whole cycles, and enough of them for some thirtieth of a second.
                const hop = @ceil(0.03 * c.rate / wave) * wave;
                return .{ .hop = hop, .long = 2 * hop, .step = speed, .cycle = @max(cycle, z.own.sample.rate * 0.006) };
            },
            .voice => {
                const step = z.own.sample.rate / c.rate * c.formant;
                // Two cycles as they were recorded, at the distance that the key asks for.
                return .{ .hop = wave, .long = @min(2 * cycle / step, 8.5 * wave), .step = step, .cycle = cycle };
            },
        }
    }
    fn sow(p: *Player, s: Shape, middle: f64, age: f32) void {
        p.last = middle;
        p.grains[p.next] = .{ .at = middle + (age - 0.5) * s.long * s.step, .step = s.step, .age = age, .each = 1 / s.long };
        p.next = (p.next + 1) % p.grains.len;
    }
    /// The place near `middle` where the wave stands as it does where the other grain will
    /// be at that time, so that the two do not cancel each other.
    fn fit(p: *const Player, c: *const Setup, middle: f64, s: Shape) f64 {
        const x = p.zone.?.own.sample.clean;
        const points = 24;
        const long: i64 = @intCast(x.len);
        const like = if (c.stretch == .length) p.last + s.hop * s.step else p.last;
        const apart: i64 = @max(1, @as(i64, @intFromFloat(s.cycle / points)));
        const reach: i64 = @intFromFloat(@ceil(s.cycle * 0.5));
        const edge = apart * (points / 2) + 1;
        const a: i64 = @intFromFloat(@round(like));
        const b: i64 = @intFromFloat(@round(middle));
        if (a < edge or a + edge >= long or b - reach - apart < edge or b + reach + apart + edge >= long) return middle;
        var want: [points]f32 = undefined;
        for (&want, 0..) |*w, k| w.* = @floatFromInt(x[@intCast(a + apart * (@as(i64, @intCast(k)) - points / 2))]);
        const leap: i64 = @max(1, @divTrunc(reach, points));
        var best = b;
        var most = -std.math.inf(f32);
        var t = -reach;
        while (t <= reach) : (t += leap) {
            const v = alike(x, &want, b + t, apart);
            if (v > most) {
                most = v;
                best = b + t;
            }
        }
        if (leap > 1) {
            const around = best;
            t = 1 - leap;
            while (t < leap) : (t += 1) {
                const v = alike(x, &want, around + t, apart);
                if (v > most) {
                    most = v;
                    best = around + t;
                }
            }
        }
        // Between the frames, by the curve through the three best ones.
        const left = alike(x, &want, best - 1, apart);
        const right = alike(x, &want, best + 1, apart);
        const bow = left - 2 * most + right;
        const between = if (bow < -1e-9) std.math.clamp(0.5 * (left - right) / bow, -0.5, 0.5) else 0;
        return @as(f64, @floatFromInt(best)) + between + (like - @round(like));
    }
    fn alike(x: []const i16, want: *const [24]f32, at: i64, apart: i64) f32 {
        var ab: f32 = 0;
        var bb: f32 = 1;
        for (want, 0..) |w, k| {
            const v: f32 = @floatFromInt(x[@intCast(at + apart * (@as(i64, @intCast(k)) - 12))]);
            ab += w * v;
            bb += v * v;
        }
        return ab / @sqrt(bb);
    }
    /// The next frame, or null behind the end. `speed` is in frames of the sound.
    fn frame(p: *Player, c: *const Setup, speed: f64, hz: f32, held: bool) ?Pair {
        const z = p.zone orelse return null;
        const ring: ?[2]f64 = if (z.loop) |l| switch (c.loop) {
            .off => null,
            .held => if (held) .{ @floatFromInt(l[0]), @floatFromInt(l[1]) } else null,
            .always, .swing => .{ @floatFromInt(l[0]), @floatFromInt(l[1]) },
        } else null;
        const pace = if (c.stretch == .tape) if (p.back) -speed else speed else p.paceOf(c);
        var out: Pair = undefined;
        if (c.stretch == .tape) {
            const fade = if (ring) |r| if (c.loop == .swing) 0 else @min(c.fade * (r[1] - r[0]), r[0], @as(f64, @floatFromInt(z.frames())) - r[1] + if (p.back) @as(f64, 0) else 1e9) else 0;
            out = read(z, &c.converter, p.at, speed, if (ring != null and fade < 1 and c.loop != .swing) z.loop else null, p.turned);
            // Near the seam, more and more of what lies before the other end.
            if (ring) |r| if (fade >= 1) {
                const left = if (p.back) p.at - r[0] else r[1] - p.at;
                if (left >= 0 and left < fade) {
                    const other = read(z, &c.converter, if (p.back) p.at + (r[1] - r[0]) else p.at - (r[1] - r[0]), speed, null, false);
                    out += (other - out) * both(@floatCast(1 - left / fade));
                }
            };
        } else {
            const s = p.shape(c, speed, hz);
            p.until -= 1;
            if (p.until <= 0) {
                p.sow(s, p.fit(c, p.at + 0.5 * s.long * pace, s), 0);
                p.until = @max(1, p.until + s.hop);
            }
            out = both(0);
            for (&p.grains) |*g| if (g.age < 1) {
                const t = 1 - @abs(2 * g.age - 1);
                const x = if (c.stretch == .length) read(z, &c.converter, g.at, g.step, null, false) else quick(z, g.at);
                out += x * both(t * t * (3 - 2 * t));
                g.at += g.step;
                g.age += g.each;
            };
            const thick = 0.5 * s.long / s.hop;
            if (thick > 1) out /= both(@sqrt(thick));
        }
        p.at += pace;
        if (ring) |r| p.turn(r, c.loop == .swing) else {
            const end: f64 = if (p.back) @floatFromInt(z.from) else @floatFromInt(z.to);
            const way = @abs(end - p.at);
            if (if (p.back) p.at <= end else p.at >= end) {
                p.zone = null;
                return null;
            }
            // The last thousandth of a second fades, for not every sound ends in silence.
            const left = way / @max(1e-9, @abs(pace));
            if (left < 48) out *= both(@floatCast(left / 48));
        }
        if (p.rise < 1) {
            out *= both(p.rise);
            p.rise = @min(1, p.rise + 1.0 / 64.0);
        }
        return out * p.gain;
    }
    fn turn(p: *Player, r: [2]f64, swing: bool) void {
        const long = r[1] - r[0];
        if (if (p.back) p.at >= r[0] else p.at < r[1]) return;
        const over = @mod(if (p.back) r[0] - p.at else p.at - r[1], long);
        p.turned = true;
        if (swing) {
            p.at = if (p.back) r[0] + over else r[1] - 1e-6 - over;
            p.back = !p.back;
        } else p.at = if (p.back) r[1] - 1e-6 - over else r[0] + over;
    }
};
/// A place between the frames, without what would be too high. Where a loop has no room to
/// fade, what lies beyond its seam is the other end of it.
fn read(z: *const Zone, converter: *const Wolf.Converter, at: f64, speed: f64, loop: ?[2]u32, turned: bool) Pair {
    @setFloatMode(.optimized);
    const s = &z.own.sample;
    if (converter.model != .clean) return s.hear(converter, std.math.clamp(at, 0, @as(f64, @floatFromInt(s.clean.len - 1))), speed);
    const Reader = Wolf.Reader;
    const wide = Reader.wide;
    var weights: [2 * Reader.most]f32 = undefined;
    const i: i64 = @intFromFloat(@floor(at));
    const taps = Reader.weigh(@floatCast(at - @floor(at)), @floatCast(speed), &weights);
    const first = i + 1 - @as(i64, @intCast(taps / 2));
    const last = first + @as(i64, @intCast(taps));
    const inside = first >= 0 and last <= s.clean.len and (loop == null or (last <= loop.?[1] and (!turned or first >= loop.?[0])));
    var out: [2]f32 = undefined;
    for (0..if (s.right == null) 1 else 2) |side| {
        const x = if (side == 0) s.clean else s.right.?.clean;
        var edge: [2 * Reader.most]i16 = undefined;
        const from = if (inside) x[@intCast(first)..][0..taps] else blk: {
            for (edge[0..taps], 0..) |*e, k| {
                var n = first + @as(i64, @intCast(k));
                if (loop) |l| {
                    const long: i64 = l[1] - l[0];
                    if (n >= l[1]) n = l[0] + @mod(n - l[0], long) else if (turned and n < l[0]) n = l[1] - 1 - @mod(@as(i64, l[0]) - 1 - n, long);
                }
                e.* = if (n < 0 or n >= x.len) 0 else x[@intCast(n)];
            }
            break :blk edge[0..taps];
        };
        var sum: Reader.Lanes = @splat(0);
        var k: usize = 0;
        while (k < taps) : (k += wide) sum += @as(Reader.Lanes, weights[k..][0..wide].*) * @as(Reader.Lanes, @floatFromInt(@as(@Vector(wide, i16), from[k..][0..wide].*)));
        out[side] = @reduce(.Add, sum) / 32768;
    }
    if (s.right == null) out[1] = out[0];
    return out;
}
/// On a curve through four frames, for grains that hardly change their speed.
fn quick(z: *const Zone, at: f64) Pair {
    const s = &z.own.sample;
    const i: i64 = @intFromFloat(@floor(at));
    if (i < 1 or i + 2 >= s.clean.len) return both(0);
    const f: f32 = @floatCast(at - @floor(at));
    const n: usize = @intCast(i - 1);
    const right = if (s.right) |x| x.clean else s.clean;
    const a = Pair{ @floatFromInt(s.clean[n]), @floatFromInt(right[n]) };
    const b = Pair{ @floatFromInt(s.clean[n + 1]), @floatFromInt(right[n + 1]) };
    const c = Pair{ @floatFromInt(s.clean[n + 2]), @floatFromInt(right[n + 2]) };
    const d = Pair{ @floatFromInt(s.clean[n + 3]), @floatFromInt(right[n + 3]) };
    const half = both(0.5);
    const one = (c - a) * half;
    const two = a - both(2.5) * b + both(2) * c - half * d;
    const three = (d - a) * half + both(1.5) * (b - c);
    return (((three * both(f) + two) * both(f) + one) * both(f) + b) / both(32768);
}

/// So many sounds can be heard from one key: those of all layers, and at the border between
/// two strengths those of two.
const cards = 4;
const Voice = struct {
    awake: bool = false,
    gate: bool = false,
    since: u64 = 0,
    key: u7 = 60,
    /// Where the pitch is, and where it goes.
    pitch: f32 = 60,
    goal: f32 = 60,
    force: f32 = 0,
    loud: f32 = 0,
    bend: f32 = 0,
    press: f32 = 0,
    pan: Pair = both(1),
    swing: f32 = 0,
    drop: f32 = 0,
    speed: [cards]f64 = @splat(0),
    hz: f32 = 440,
    sway: f32 = 0,
    amp: Envelope = .{},
    shade: Envelope = .{},
    filter: [2]dsp.Svf = @splat(.{}),
    set: [2]dsp.Svf.Setup = @splat(.{}),
    players: [cards]Player = @splat(.{}),
    last: Pair = both(0),
    /// What was cut off runs out in a moment instead of stopping dead.
    ghost: Pair = both(0),
};
/// Main and audio thread: what the panel shows.
pub const Display = struct {
    held: [2]std.atomic.Value(u64) = @splat(.init(0)),
    count: std.atomic.Value(u32) = .init(0),
    /// For each voice the zone that it plays and one more, and behind it the frame.
    at: [Voices.capacity]std.atomic.Value(u64) = @splat(.init(0)),
    scope: [256]std.atomic.Value(f32) = @splat(.init(0)),
    cursor: std.atomic.Value(u32) = .init(0),
    /// How loud it is at the jack for sampling.
    input: std.atomic.Value(f32) = .init(0),
};
/// Takes down what comes in through the jack. The main thread brings the room for it and
/// takes it away again, and in between only the audio thread writes.
pub const Deck = struct {
    pub const State = enum(u8) { empty, armed, rolling, stopping, done };
    /// Kept from the time before it has heard anything.
    pub const before = 1024;
    state: std.atomic.Value(State) = .init(.empty),
    room: []Pair = &.{},
    /// Frames written, the first `before` of them round and round.
    length: std.atomic.Value(u32) = .init(0),
    waited: u32 = 0,

    fn take(d: *Deck, x: Pair) void {
        switch (d.state.load(.acquire)) {
            .empty, .done => {},
            .armed => {
                d.room[d.waited % before] = x;
                d.waited += 1;
                if (dsp.loudest(x) < 0.012) return;
                d.length.store(before, .monotonic);
                _ = d.state.cmpxchgStrong(.armed, .rolling, .acq_rel, .acquire);
            },
            .rolling => {
                const n = d.length.load(.monotonic);
                if (n < d.room.len) {
                    d.room[n] = x;
                    d.length.store(n + 1, .release);
                } else d.state.store(.done, .release);
            },
            .stopping => d.state.store(.done, .release),
        }
    }
};

map: std.atomic.Value(?*Map) = .init(null),
keys: Voices = .{},
voices: [Voices.capacity]Voice = @splat(.{}),
used: usize = 0,
turns: [128]u32 = @splat(0),
lastly: ?f32 = null,
display: Display = .{},
deck: Deck = .{},
/// What the panel in the rack shows. Main thread.
rack_page: usize = 0,

pub fn create(alloc: std.mem.Allocator) !*Keys {
    Wolf.readies();
    const k = try alloc.create(Keys);
    k.* = .{};
    return k;
}
pub fn destroy(k: *Keys, alloc: std.mem.Allocator) void {
    if (k.map.raw) |x| x.destroy();
    alloc.free(k.deck.room);
    alloc.destroy(k);
}
/// Main thread: what it plays from here on. It is one that has nothing yet.
pub fn give(k: *Keys, map: *Map) void {
    std.debug.assert(k.map.raw == null);
    k.map.store(map, .release);
}
/// Main thread: waits for a sound at the jack.
pub fn arm(k: *Keys, alloc: std.mem.Allocator, rate: f32) !void {
    switch (k.deck.state.load(.acquire)) {
        .empty => {},
        .done => alloc.free(k.deck.room),
        else => return,
    }
    k.deck.state.store(.empty, .release);
    k.deck.room = &.{};
    k.deck.room = try alloc.alloc(Pair, Deck.before + @min(Wolf.Own.longest - Deck.before, @as(usize, @intFromFloat(rate)) * (Wolf.Own.seconds - 1)));
    @memset(k.deck.room[0..Deck.before], both(0));
    k.deck.waited = 0;
    k.deck.length.store(0, .monotonic);
    k.deck.state.store(.armed, .release);
}
/// Main thread: the recording is over, or nothing came.
pub fn stop(k: *Keys) void {
    for ([_]Deck.State{ .armed, .rolling }) |x| _ = k.deck.state.cmpxchgStrong(x, .stopping, .acq_rel, .acquire);
}
/// Main thread, once the deck is done: what was recorded, as a sound. Null if that was nothing.
pub fn recorded(k: *Keys, alloc: std.mem.Allocator, title: []const u8, rate: f32) !?*Map.Own {
    std.debug.assert(k.deck.state.load(.acquire) == .done);
    defer {
        k.deck.state.store(.empty, .release);
        alloc.free(k.deck.room);
        k.deck.room = &.{};
    }
    const n = k.deck.length.load(.acquire);
    if (n < Deck.before + 256) return null;
    // The part that went round begins with its oldest frame.
    const waited = k.deck.waited;
    const first: usize = if (waited < Deck.before) 0 else waited % Deck.before;
    const early = if (waited < Deck.before) waited else Deck.before;
    const all = early + n - Deck.before;
    const x = try alloc.alloc(f32, 2 * all);
    defer alloc.free(x);
    for (0..all) |i| {
        const v = k.deck.room[if (i < early) (first + i) % Deck.before else Deck.before + i - early];
        x[i] = v[0];
        x[all + i] = v[1];
    }
    return try Map.Own.pair(alloc, title, @intFromFloat(@round(rate)), x[0..all], x[all..]);
}

fn raw(m: *const Module, id: Id) f32 {
    const i = @backingInt(id);
    return if (params[i].log) @exp2(m.smooth[i]) else m.smooth[i];
}
fn part(m: *const Module, id: Id) f32 {
    return raw(m, id) * 0.01;
}
fn pick(m: *const Module, comptime E: type, id: Id) E {
    return @fromBackingInt(@intCast(m.nearest(@backingInt(id))));
}
/// Frames between two looks at pitch and cutoff.
const stride = 16;

fn strike(k: *Keys, m: *const Module, v: *Voice, c: *const Setup, map: *const Map, note: u7, force: f32) void {
    v.ghost += v.last;
    v.last = both(0);
    v.awake = true;
    v.amp = .{ .stage = .attack };
    v.shade = .{ .stage = .attack };
    v.filter = @splat(.{});
    v.swing = 0;
    v.drop = raw(m, .p_env) * 0.1;
    v.key = note;
    v.players = @splat(.{});
    const strength: u7 = @intFromFloat(std.math.clamp(@round(force * 127), 1, 127));
    const turn = k.turns[note];
    k.turns[note] +%= 1;
    var n: usize = 0;
    for (0..Map.layers) |layer| {
        if (n < cards) n = k.lay(m, v, c, map, note, strength, turn, layer, n);
    }
}
fn lay(k: *Keys, m: *const Module, v: *Voice, c: *const Setup, map: *const Map, note: u7, strength: u7, turn: u32, layer: usize, n: usize) usize {
    const z = map.find(note, strength, turn, layer) orelse return n;
    k.aim(m, v, c, z, n);
    // Near the border between two strengths, both are heard.
    var share: f32 = 0;
    var other: ?*const Zone = null;
    if (c.layers > 0 and n + 1 < cards) for ([_]i32{ @as(i32, z.loud) + 1, @as(i32, z.soft) - 1 }) |beyond| {
        if (beyond < 1 or beyond > 127) continue;
        const off: f32 = @abs(@as(f32, @floatFromInt(beyond)) - @as(f32, @floatFromInt(strength)));
        if (off > c.layers) continue;
        other = map.find(note, @intCast(beyond), turn, layer) orelse continue;
        share = 0.5 * (1 - (off - 1) / c.layers);
        break;
    };
    v.players[n].begin(z, c, @sqrt(1 - share), v.speed[n], v.hz);
    const o = other orelse return n + 1;
    k.aim(m, v, c, o, n + 1);
    v.players[n + 1].begin(o, c, @sqrt(share), v.speed[n + 1], v.hz);
    return n + 2;
}
/// How fast a player has to go for the pitch that its voice has now.
fn aim(_: *const Keys, m: *const Module, v: *Voice, c: *const Setup, z: *const Zone, i: usize) void {
    const pitch = (if (z.fixed) z.root else v.pitch) + raw(m, .tune) * 0.1 + v.drop + v.sway;
    v.hz = 440 * @exp2((pitch - 69) / 12);
    v.speed[i] = @as(f64, @min(64, @exp2((pitch - z.root) / 12))) * z.own.sample.rate / c.rate;
}

pub fn process(k: *Keys, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const used: usize = @intCast(if (m.nearest(@backingInt(Id.play)) != 0) 1 else std.math.clamp(m.nearest(@backingInt(Id.voices)), 1, Voices.capacity));
    if (from == 0) {
        if (k.keys.retune(ctx.tuning)) for (&k.voices, &k.keys.list) |*v, *key| if (key.note) |n| {
            v.goal = k.keys.pitchOf(n.pitch);
        };
        if (in.rewired) {
            k.keys.clear();
            k.voices = @splat(.{});
        }
        _ = m.follow(ctx.frames);
        if (used != k.used) {
            if (k.used != 0) k.keys.recallLast(used);
            // Those that are gone ring out.
            for (k.voices[@min(used, k.used)..]) |*v| {
                v.gate = false;
                if (v.awake) v.amp.stage = .release;
            }
            k.used = used;
        }
    }
    const rate = m.rate;
    const map = k.map.load(.acquire);
    const model = models[@intCast(m.nearest(@backingInt(Id.character)))];
    const c = Setup{
        .rate = rate,
        .stretch = pick(m, Stretch, .stretch),
        .pace = part(m, .speed),
        .formant = @exp2(raw(m, .formant) / 120),
        .start = part(m, .start),
        .back = m.nearest(@backingInt(Id.reverse)) != 0,
        .loop = pick(m, Loop, .loop),
        .fade = part(m, .fade),
        .converter = .init(&.{ .model = model, .crush = 1 - part(m, .clock), .drive = 0, .bits = 16 }),
        .layers = raw(m, .layers),
    };
    const legato = m.nearest(@backingInt(Id.play)) == 2;
    const glide = raw(m, .glide);
    const slide = if (glide < 1) 1 else 1 - @exp(-3 * stride / (glide * 0.001 * rate));
    const amp = Times.init(.{ raw(m, .attack), raw(m, .decay), raw(m, .release) }, part(m, .sustain), rate);
    const shade = Times.init(.{ raw(m, .f_attack), raw(m, .f_decay), raw(m, .f_release) }, part(m, .f_sustain), rate);
    const plays_on = m.nearest(@backingInt(Id.key_up)) != 0;
    const fall = @exp(-@as(f32, stride) / (raw(m, .p_decay) * 0.001 * rate / 3));
    const turning = raw(m, .lfo_hz) * 0.01 * stride / rate;
    const vibrato = raw(m, .vibrato) * 0.01;
    const wah = part(m, .wah);
    const tremolo = part(m, .tremolo);
    const touch = part(m, .velocity);
    const width = part(m, .spread);
    const press = part(m, .press);
    const filter = pick(m, Filter, .filter);
    const base = m.smooth[@backingInt(Id.cutoff)];
    const q = 0.55 * @exp2(part(m, .reso) * 4.6);
    const drive = 1 + 7 * part(m, .drive) * part(m, .drive);
    const f_env = part(m, .f_env) * 7;
    const volume = part(m, .volume) * part(m, .volume);
    const calm = dsp.reach(8, rate / stride);
    const dying = @exp(-1 / (0.002 * rate));
    const lists = in.notes[0..in.note_count];
    const events = for (lists) |l| {
        if (l.count != 0 or l.turns != 0) break true;
    } else false;
    var input = k.display.input.load(.monotonic);
    var cursor = k.display.cursor.load(.monotonic);

    for (from..to) |i| {
        const heard = in.get(3, 0, i);
        input = @max(dsp.loudest(heard), input * 0.9998);
        k.deck.take(if (std.math.isFinite(heard[0]) and std.math.isFinite(heard[1])) heard else both(0));
        if (events) k.keys.receive(lists, i, used, legato);
        var sum = both(0);
        var level: f32 = 0;
        for (&k.voices, &k.keys.list, 0..) |*v, *key, n| {
            var fresh = false;
            if (n < used) if (key.note) |note| {
                if (v.since != key.since or !v.gate) {
                    v.since = key.since;
                    v.goal = k.keys.pitchOf(note.pitch);
                    const slides = legato and v.gate and v.awake and !key.low;
                    key.low = false;
                    if (!slides) {
                        v.pitch = if (glide >= 1) (if (used == 1 and v.awake) v.pitch else k.lastly orelse v.goal) else v.goal;
                        v.force = key.velocity;
                        v.loud = 1 - touch * (1 - key.velocity * key.velocity);
                        v.bend = k.keys.bend.target(key.lane);
                        v.press = 0;
                        const angle = (std.math.clamp((v.goal - 60) / 30, -1, 1) * width + 1) * std.math.pi / 4;
                        v.pan = .{ @cos(angle) * std.math.sqrt2, @sin(angle) * std.math.sqrt2 };
                        if (map) |x| k.strike(m, v, &c, x, note.pitch, key.velocity);
                        fresh = true;
                    }
                    v.gate = true;
                    k.lastly = v.goal;
                }
            } else if (v.gate) {
                v.gate = false;
                if (!plays_on) {
                    v.amp.stage = .release;
                    v.shade.stage = .release;
                }
            };
            sum += v.ghost;
            v.ghost = if (dsp.loudest(v.ghost) < 1e-6) both(0) else v.ghost * both(dying);
            if (!v.awake) continue;
            if (fresh or i % stride == 0) {
                const lane = key.lane;
                v.pitch += (v.goal - v.pitch) * slide;
                v.bend += (k.keys.bend.target(lane) - v.bend) * calm;
                v.press += (@max(key.press, key.axes[1], k.keys.pressure.target(lane)) - v.press) * calm;
                v.swing += turning;
                v.swing -= @floor(v.swing);
                const wave = @sin(tau * v.swing);
                if (!fresh) v.drop *= fall;
                v.sway = v.bend * raw(m, .bend) + key.axes[0] * 12 + std.math.clamp(in.cvAt(1, 0, i), -10, 10) * 12 +
                    wave * (vibrato + 0.5 * k.keys.modulation.target(lane) + 0.4 * press * v.press);
                for (&v.players, 0..) |*p, j| if (p.zone) |z| k.aim(m, v, &c, z, j);
                if (filter != .off) {
                    const octaves = base + v.shade.level * f_env + part(m, .f_keys) * (v.pitch - 60) / 12 - part(m, .f_velocity) * 4 * (1 - v.force) +
                        wave * wah * 2 + press * v.press * 2 + key.axes[2] * 2 + std.math.clamp(in.cvAt(2, 0, i), -10, 10);
                    const hz = @exp2(std.math.clamp(octaves, 4, 15));
                    // Fully open, it is as if there were no filter.
                    v.set = if (filter != .high and filter != .band and dsp.open(hz)) @splat(.{}) else switch (filter) {
                        .low24 => .{ .init(.low, hz, 0.54, 0, rate), .init(.low, hz, 1.3 / 0.55 * q, 0, rate) },
                        .low12 => .{ .init(.low, hz, 0.72 / 0.55 * q, 0, rate), .{} },
                        .band => .{ .init(.band, hz, q, 0, rate), .{} },
                        .high => .{ .init(.high, hz, 0.72 / 0.55 * q, 0, rate), .{} },
                        .off => unreachable,
                    };
                }
            }
            var x = both(0);
            var over = true;
            for (&v.players, v.speed) |*p, speed| if (p.frame(&c, speed, v.hz, v.gate)) |y| {
                x += y;
                over = false;
            };
            if (drive > 1.0001) x = dsp.tanh(x * both(drive)) / both(@sqrt(drive));
            if (filter != .off) {
                x = v.filter[0].tick(&v.set[0], x);
                if (filter == .low24) x = v.filter[1].tick(&v.set[1], x);
            }
            const env = v.amp.next(&amp);
            _ = v.shade.next(&shade);
            level = @max(level, env);
            const shake = 1 - tremolo * (0.5 - 0.5 * @cos(tau * v.swing));
            v.last = x * v.pan * both(env * v.loud * shake);
            sum += v.last;
            if (v.amp.stage == .idle or over) {
                // The filter may still ring. That runs out with the rest.
                v.ghost += v.last;
                v.last = both(0);
                v.awake = false;
            }
        }
        const out = sum * both(volume);
        m.out[0].audio.data[0][i] = if (m.offline) out else dsp.limit(out, 1);
        m.out[1].cv.data[0][i] = level;
        if (i % 4 == 0) {
            k.display.scope[cursor % 256].store((out[0] + out[1]) * 0.5, .monotonic);
            cursor +%= 1;
        }
    }
    k.display.cursor.store(cursor, .release);
    k.display.input.store(input, .monotonic);
    k.tell(map);
}
fn tell(k: *Keys, map: ?*const Map) void {
    var held = [2]u64{ 0, 0 };
    var many: u32 = 0;
    for (&k.voices, &k.display.at) |*v, *at| {
        if (v.awake) many += 1;
        if (v.gate) held[v.key / 64] |= @as(u64, 1) << @truncate(v.key);
        const z = if (v.awake) v.players[0].zone else null;
        at.store(if (z != null and map != null) @as(u64, (@intFromPtr(z.?) - @intFromPtr(map.?.zones.ptr)) / @sizeOf(Zone) + 1) << 32 | @as(u32, @intFromFloat(@max(0, v.players[0].at))) else 0, .monotonic);
    }
    for (&k.display.held, held) |*to, x| to.store(x, .monotonic);
    k.display.count.store(many, .monotonic);
}
test {
    _ = @import("sample_keys_tests.zig");
}
