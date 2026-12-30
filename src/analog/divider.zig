//! An instrument in which every key sounds by itself, as in the PS series of
//! Korg. Twelve oscillators run at the top, one for each note of the scale, and
//! below each of them a divider halves it once for every octave. Behind every
//! key stand an envelope and a filter of its own, so that no key ever takes
//! anything away from another one. After all of them come three peaks that
//! wander, as the resonators of the PS-3300 do.
//!
//! Nothing here is taken from a schematic. The dividers count, and what they
//! count is turned into waves whose corners are rounded so that they do not fold
//! back. The envelopes charge as capacitors do, and the filters have two poles.
const std = @import("std");
const w = @import("wide.zig");
const V = w.V;
const all = w.all;
const Flags = @Vector(w.lanes, bool);
const Divider = @This();

/// As many as MIDI has.
pub const keys = 128;
/// The top octave begins here: each of the others is one of its halves.
const top = 120;
pub const Wave = enum { saw, square, pulse, triangle };
pub const Temper = enum { equal, just, pythagorean, meantone, werckmeister };
/// How far each note of the scale is from even steps, in cents, from C on.
pub const temperaments = [_][12]f32{
    @splat(0),
    // Pure thirds and fifths over C.
    .{ 0, 11.73, 3.91, 15.64, -13.69, -1.96, -9.78, 1.96, 13.69, -15.64, 17.6, -11.73 },
    // Pure fifths from E flat to G sharp.
    .{ 0, 13.69, 3.91, -5.87, 7.82, -1.96, 11.73, 1.96, 15.64, 5.87, -3.91, 9.78 },
    // Fifths that are a quarter of a comma narrow.
    .{ 0, -23.95, -6.84, 10.26, -13.69, 3.42, -20.53, -3.42, -27.37, -10.26, 6.84, -17.11 },
    // The third of Werckmeister's, in which every key can be played.
    .{ 0, -9.78, -7.82, -5.87, -9.78, -1.96, -11.73, -3.91, -7.82, -11.73, -3.91, -7.82 },
};
/// Everything that the knobs say, and the wheels of the keyboard.
pub const Setup = struct {
    wave: Wave = .saw,
    /// How much of a cycle a pulse is high, and how far the LFO moves that.
    width: f32 = 0.3,
    pwm: f32 = 0,
    octave: i32 = 0,
    temper: Temper = .equal,
    /// The tuning of the song, in half steps for each of the twelve. The other octaves are
    /// halves of these, so a scale that does not repeat after an octave is only right in
    /// the one above middle C.
    song: [12]f32 = @splat(0),
    /// How far the oscillators and the filters are from each other.
    drift: f32 = 0,
    /// Hertz at middle C, the resonance from 0 to 1, how many octaves five an
    /// envelope moves it, and how far it goes along with the keys.
    cutoff: f32 = 2000,
    resonance: f32 = 0.3,
    envelope: f32 = 0,
    follow: f32 = 0.6,
    /// Seconds, and a level.
    attack: f64 = 0.005,
    decay: f64 = 1,
    sustain: f32 = 0.7,
    release: f64 = 0.4,
    velocity: f32 = 0.4,
    /// Hertz of the slow wave, and how far it moves the pitch, in cents.
    rate: f32 = 5,
    vibrato: f32 = 0,
    /// Octaves, from the wheel for the pitch.
    bend: f32 = 0,
    /// The other wheel adds to the vibrato.
    wheel: f32 = 0,
    /// How much of the sound goes through the peaks, where the lowest one rests,
    /// and how far they wander.
    peaks: f32 = 0,
    peak: f32 = 400,
    sweep: f32 = 0.3,
    /// How far apart the notes of the scale stand between left and right.
    spread: f32 = 0.5,
    level: f32 = 1,
    /// Octaves that a cable adds to the cutoff of all keys.
    open: f32 = 0,
};
/// What the twelve at the top and the keys are doing.
pub const Master = struct {
    /// Whole cycles, and how far the next one is.
    count: u32 = 0,
    phase: f64 = 0,
    own: f32 = 0,
    drift: f64 = 0,
};

rate: f32,
masters: [12]Master = @splat(.{}),
/// How many hands currently open each gate. A limited keyboard also remembers
/// suspended keys, so lifting the newest one can bring its predecessor back.
held: [keys]u8 = @splat(0),
fingers: [keys]u8 = @splat(0),
order: [keys]u7 = undefined,
count: usize = 0,
key_limit: usize = 0,
stolen: [keys]bool = @splat(false),
/// The envelope of each key.
level: [keys]f32 = @splat(0),
rising: [keys]bool = @splat(false),
touch: [keys]f32 = @splat(1),
press: [keys]f32 = @splat(0),
/// What the two capacitors of each filter hold.
one: [keys]f32 = @splat(0),
two: [keys]f32 = @splat(0),
/// How far the filter of each key is from the others, from -1 to 1.
own: [keys]f32,
/// The slow wave, in cycles, and the one that moves the peaks.
slow: f64 = 0,
wander: f64 = 0,
/// Two capacitors for each of the three peaks, left and right.
peak_state: [2][3][2]f32 = @splat(@splat(.{ 0, 0 })),
random: std.Random.DefaultPrng,

pub fn init(rate: f32, seed: u32) Divider {
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    var d = Divider{ .rate = rate, .own = undefined, .random = random };
    for (&d.masters) |*m| m.* = .{ .own = r.float(f32) * 2 - 1, .phase = r.float(f64) };
    for (&d.own) |*x| x.* = r.float(f32) * 2 - 1;
    d.random = random;
    return d;
}
pub fn down(d: *Divider, key: u7, velocity: f32) void {
    if (d.fingers[key] > 0) d.removeKey(key);
    d.fingers[key] +|= 1;
    d.order[d.count] = key;
    d.count += 1;
    d.held[key] = d.fingers[key];
    d.rising[key] = true;
    d.stolen[key] = false;
    d.touch[key] = velocity;
    if (d.key_limit != 0) d.allocate();
}
pub fn up(d: *Divider, key: u7) void {
    if (d.fingers[key] == 0) return;
    d.fingers[key] -= 1;
    d.held[key] -|= 1;
    if (d.fingers[key] != 0) return;
    d.removeKey(key);
    if (d.key_limit != 0) d.allocate();
}
fn removeKey(d: *Divider, key: u7) void {
    const i = std.mem.findScalar(u7, d.order[0..d.count], key).?;
    d.count -= 1;
    std.mem.copyForwards(u7, d.order[i..d.count], d.order[i + 1 .. d.count + 1]);
}
pub fn setKeyLimit(d: *Divider, limit: usize) void {
    if (limit == d.key_limit) return;
    d.key_limit = limit;
    d.allocate();
}
fn allocate(d: *Divider) void {
    const first = if (d.key_limit == 0) 0 else d.count -| d.key_limit;
    for (d.order[0..d.count], 0..) |key, i| {
        if (i < first) {
            d.held[key] = 0;
        } else if (d.held[key] == 0) {
            d.held[key] = d.fingers[key];
            d.stolen[key] = false;
            d.rising[key] = true;
        }
    }
    // A release of several seconds must not turn a mono line into a chord.
    // Once every gate is occupied, fade the unassigned keys quickly.
    if (d.key_limit != 0 and d.count >= d.key_limit) {
        for (d.held, 0..) |hands, k| if (hands == 0) {
            d.stolen[k] = true;
            d.rising[k] = false;
        };
    }
}
/// Lets go of everything, and lets it be silent at once.
pub fn clear(d: *Divider) void {
    d.held = @splat(0);
    d.fingers = @splat(0);
    d.count = 0;
    d.stolen = @splat(false);
    d.level = @splat(0);
    d.rising = @splat(false);
    d.press = @splat(0);
    d.one = @splat(0);
    d.two = @splat(0);
    d.peak_state = @splat(@splat(.{ 0, 0 }));
}
pub fn sounds(d: *const Divider, key: usize) bool {
    return d.held[key] > 0 or d.level[key] > 0;
}

/// The share of the way that stays after one sample.
fn stays(rate: f32, seconds: f64) f32 {
    return @floatCast(@exp(-1 / (@as(f64, rate) * @max(seconds, 1e-4))));
}
/// What rounds a step of two at the start of a cycle, so that it does not fold
/// back.
fn rounded(t: V, step: V) V {
    const early = t / step;
    const late = (t - all(1)) / step;
    const a = early + early - early * early - all(1);
    const b = late * late + late + late + all(1);
    return @select(f32, t < step, a, @select(f32, t > all(1) - step, b, all(0)));
}
fn fraction(x: V) V {
    return x - @floor(x);
}

/// Writes the sound of all keys into these frames, which are a block at the most.
pub fn render(d: *Divider, s: *const Setup, out: []@Vector(2, f32)) void {
    @memset(out, @splat(0));
    const frames = out.len;
    const seconds = @as(f64, @floatFromInt(frames)) / d.rate;
    const vibrato = @sin(std.math.tau * d.slow);
    const swings = (s.vibrato + s.wheel * 60) / 1200 * @as(f32, @floatCast(vibrato));
    // The twelve at the top, in cycles for each sample.
    var paces: [12]f64 = undefined;
    const r = d.random.random();
    // A scale takes the place of the temperament. Another pitch for all does not.
    const scale = for (s.song[1..]) |x| {
        if (@abs(x - s.song[0]) > 1e-4) break true;
    } else false;
    for (&d.masters, &paces, temperaments[@backingInt(if (scale) .equal else s.temper)], s.song, 0..) |*m, *pace, cents, song, i| {
        const way = seconds / 4;
        m.drift += (r.float(f64) * 2 - 1) * 0.0017 * @sqrt(6 * way) - m.drift * way;
        const off = cents / 1200 + @as(f64, s.drift) * (m.own * 0.004 + m.drift);
        const note = @as(f64, @floatFromInt(top + i));
        pace.* = 440 * @exp2((note - 69) / 12.0 + @as(f64, song) / 12 + off + s.bend + swings) / d.rate;
    }
    defer {
        for (&d.masters, paces) |*m, pace| {
            const there = m.phase + pace * @as(f64, @floatFromInt(frames));
            m.count +%= @intFromFloat(there);
            m.phase = there - @floor(there);
        }
        d.slow = @mod(d.slow + s.rate * seconds, 1);
        d.wander = @mod(d.wander + s.rate * 0.037 * seconds, 1);
        d.resonate(s, out);
    }
    var list: [keys]u8 = undefined;
    var many: usize = 0;
    for (0..keys) |k| if (d.sounds(k)) {
        list[many] = @intCast(k);
        many += 1;
    };
    var from: usize = 0;
    while (from < many) : (from += w.lanes) d.eight(s, list[from..@min(many, from + w.lanes)], &paces, out);
}

/// Up to eight keys side by side.
fn eight(d: *Divider, s: *const Setup, list: []const u8, paces: *const [12]f64, out: []@Vector(2, f32)) void {
    var start: [w.lanes]f32 = @splat(0);
    var step: [w.lanes]f32 = @splat(0.01);
    var level: [w.lanes]f32 = @splat(0);
    var rising: [w.lanes]bool = @splat(false);
    var gate: [w.lanes]bool = @splat(false);
    var stolen: [w.lanes]bool = @splat(false);
    var one: [w.lanes]f32 = @splat(0);
    var two: [w.lanes]f32 = @splat(0);
    var octaves: [w.lanes]f32 = @splat(0);
    var loud: [w.lanes]f32 = @splat(0);
    var left: [w.lanes]f32 = @splat(0);
    var right: [w.lanes]f32 = @splat(0);
    const base = std.math.log2(s.cutoff) + s.open;
    for (list, 0..) |key, i| {
        const note = key % 12;
        const m = &d.masters[note];
        // How often the top is halved for this key, after the knob for octaves.
        const halved: i32 = @as(i32, (top / 12)) - @as(i32, key / 12) - s.octave;
        const whole: u32 = if (halved > 0) m.count & ((@as(u32, 1) << @intCast(halved)) - 1) else 0;
        const over = std.math.ldexp(@as(f64, 1), -halved);
        const there = (@as(f64, @floatFromInt(whole)) + m.phase) * over;
        start[i] = @floatCast(there - @floor(there));
        const pace = paces[note] * over;
        step[i] = @floatCast(@min(pace, 0.45));
        level[i] = d.level[key];
        rising[i] = d.rising[key];
        gate[i] = d.held[key] > 0;
        stolen[i] = d.stolen[key];
        one[i] = d.one[key];
        two[i] = d.two[key];
        const along = (@as(f32, @floatFromInt(key)) - 60) / 12;
        octaves[i] = base + along * s.follow + d.press[key] * 2 + d.own[key] * 0.15 * s.drift;
        // What is too high for the rate does not sound.
        const heard: f32 = if (pace < 0.45) 1 else 0;
        loud[i] = heard * s.level * 0.17 * (1 - s.velocity + s.velocity * d.touch[key]);
        // Every other note of the scale is on the other side.
        const side: f32 = if (note % 2 == 0) -1 else 1;
        const place = s.spread * side * (0.35 + 0.65 * @as(f32, @floatFromInt(note)) / 11);
        const angle = (place + 1) * std.math.pi / 4.0;
        left[i] = @cos(angle) * std.math.sqrt2;
        right[i] = @sin(angle) * std.math.sqrt2;
    }
    var y: V = level;
    var up_now: Flags = rising;
    const held: Flags = gate;
    var a: V = one;
    var b: V = two;
    const phase: V = start;
    const pace: V = step;
    const aim = all(1.745);
    const attack = all(stays(d.rate, s.attack / @log(1.745 / 0.745)));
    const decay = all(stays(d.rate, s.decay / 2.13));
    const release = @select(f32, @as(Flags, stolen), all(stays(d.rate, 0.0005)), all(stays(d.rate, s.release / 2.13)));
    const sustain = all(s.sustain);
    const damp = all(2 - 1.93 * s.resonance);
    const swung = s.width + s.pwm * 0.45 * @as(f32, @floatCast(@sin(std.math.tau * d.slow)));
    const width = all(std.math.clamp(if (s.wave == .square) 0.5 else swung, 0.03, 0.97));
    // Saws and pulses of one cycle are not equally loud.
    const lift = all(if (s.wave == .saw) 1 else 0.75);
    // The filters follow their envelopes sixteen samples at a time.
    var done: usize = 0;
    while (done < out.len) {
        const long = @min(16, out.len - done);
        const cut = w.exp2(@as(V, octaves) + y * all(s.envelope * 5));
        const g = @tan(@min(all(0.45), cut / all(d.rate)) * all(std.math.pi));
        const a1 = all(1) / (all(1) + g * (g + damp));
        const a2 = g * a1;
        const a3 = g * a2;
        for (out[done..][0..long], done..) |*frame, i| {
            // The attack heads past where it ends, and then the decay begins.
            const climbs = up_now;
            const climbed = @min(all(1), aim + (y - aim) * attack);
            const falls = sustain + (y - sustain) * decay;
            const fades = y * release;
            y = @select(f32, climbs, climbed, @select(f32, held, falls, @select(f32, fades > all(1e-4), fades, all(0))));
            up_now = up_now & (y < all(1));
            const t = fraction(phase + pace * all(@floatFromInt(i)));
            const wave = switch (s.wave) {
                .saw => t + t - all(1) - rounded(t, pace),
                .square, .pulse => @select(f32, t < width, all(1), all(-1)) - (width + width - all(1)) + rounded(t, pace) - rounded(fraction(t - width + all(1)), pace),
                .triangle => all(1) - all(4) * @abs(t - all(0.5)),
            } * lift;
            const v3 = wave - b;
            const v1 = a1 * a + a2 * v3;
            const v2 = b + a2 * a + a3 * v3;
            a = v1 + v1 - a;
            b = v2 + v2 - b;
            const sound = v2 * y * @as(V, loud);
            frame.* += .{ @reduce(.Add, sound * @as(V, left)), @reduce(.Add, sound * @as(V, right)) };
        }
        done += long;
    }
    const levels: [w.lanes]f32 = y;
    const still: [w.lanes]bool = up_now;
    const ones: [w.lanes]f32 = a;
    const twos: [w.lanes]f32 = b;
    for (list, 0..) |key, i| {
        d.level[key] = levels[i];
        d.rising[key] = still[i];
        // A key that has faded leaves its filter empty.
        const rests = levels[i] == 0 and d.held[key] == 0;
        const good = @abs(ones[i]) + @abs(twos[i]) < 1000;
        d.one[key] = if (rests or !good) 0 else ones[i];
        d.two[key] = if (rests or !good) 0 else twos[i];
        if (rests) d.press[key] = 0;
    }
}

/// Three narrow bands side by side, which the second slow wave moves up and
/// down, mixed with the sound as it was.
fn resonate(d: *Divider, s: *const Setup, out: []@Vector(2, f32)) void {
    if (s.peaks <= 0) return;
    const at = 1 - 4 * @abs(d.wander - 0.5);
    const moved = s.peak * @as(f32, @floatCast(@exp2(at * 2 * s.sweep)));
    const damp: f32 = 0.125;
    var bands: [3][3]f32 = undefined;
    for (&bands, [3]f32{ 1, 2.3, 4.9 }) |*c, times| {
        const g = @tan(std.math.pi * @min(moved * times / d.rate, 0.45));
        const a1 = 1 / (1 + g * (g + damp));
        c.* = .{ a1, g * a1, g * g * a1 };
    }
    inline for (0..2) |side| {
        var state = d.peak_state[side];
        for (out) |*frame| {
            const x = frame[side];
            var sum: f32 = 0;
            for (&state, bands) |*z, c| {
                const v3 = x - z[1];
                const v1 = c[0] * z[0] + c[1] * v3;
                const v2 = z[1] + c[1] * z[0] + c[2] * v3;
                z.* = .{ 2 * v1 - z[0], 2 * v2 - z[1] };
                // As loud at its own frequency as what went in.
                sum += v1 * damp;
            }
            frame[side] = x * (1 - s.peaks) + sum * 1.5 * s.peaks;
        }
        for (&state) |*z| if (!(@abs(z[0]) + @abs(z[1]) < 1000)) {
            z.* = .{ 0, 0 };
        };
        d.peak_state[side] = state;
    }
}
