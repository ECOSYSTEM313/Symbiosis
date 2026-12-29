//! The granular oscillator of GLIESE_710: a cloud of short grains from a
//! morphing table, and a body of tuned resonators for it to excite.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Granular = @This();
const Clip = @import("clip.zig");
pub const Trigger = enum { cloud, burst, audio };
pub const Window = enum { hann, triangle, gauss, tukey, square, swell, decay };
pub const Body = enum { off, glass, metal, wood, plate, string, drum, pipe, alien };
/// A mono history written at the render rate. The next write is at `head`.
/// The caller keeps it zeroed until sound arrives. Grains retain indices,
/// never a pointer to the source between samples.
pub const Live = struct {
    pub const size = 16384;
    data: *const [size]f32,
    head: usize,

    fn read(l: Live, at: f64) f32 {
        const base = @floor(at);
        const i: usize = @bitCast(@as(isize, @intFromFloat(base)));
        const a = l.data[i & (size - 1)];
        const b = l.data[(i +% 1) & (size - 1)];
        const y = m.lerp(a, b, @floatCast(at - base));
        return if (std.math.isFinite(y)) m.clamp(y, -4, 4) else 0;
    }
};
pub const Params = struct {
    trigger: Trigger = .cloud,
    window: Window = .hann,
    position: f32 = 0.5,
    size_ms: f32 = 120,
    /// Grains per second.
    density: f32 = 35,
    pitch: f32 = 0,
    /// Random pitch, in semitones either way.
    cloud: f32 = 0,
    spray: f32 = 0.18,
    jitter: f32 = 0.04,
    width: f32 = 0.7,
    reverse: f32 = 0,
    scan: f32 = 0,
    freeze: f32 = 0,
    body: Body = .off,
    body_size: f32 = 0.5,
    body_decay: f32 = 0.5,
    body_damping: f32 = 0.35,
    body_bright: f32 = 0.6,
    body_inharmonic: f32 = 0.2,
    body_excite: f32 = 0.7,
    body_mix: f32 = 0,
    body_spread: f32 = 0.5,
    body_modes: usize = 16,
    /// Grains of this in place of the built-in sound, if it is there.
    mine: ?*const Clip = null,
    /// A live stream at middle C, when no clip is loaded.
    live: ?Live = null,
};
pub const max_grains = 96;
const Mask = @Int(.unsigned, max_grains);
const max_modes = 32;
const frames = 128;
const cycle = 512;
/// One cycle per frame. The first is dull and the last is bright.
var source: [frames][cycle]f32 = undefined;
var ready = false;
/// Main thread, before the first use.
pub fn prepare() void {
    if (ready) return;
    for (&source, 0..) |*frame, f| {
        const morph = m.fl(f) / (frames - 1);
        const odd = 0.35 + 0.55 * @sin(m.pi * morph);
        const last: usize = @intFromFloat(@round(4 + 34 * morph));
        var gain: [41]f32 = undefined;
        var norm: f32 = 1;
        for (2..last + 1) |h| {
            const n = m.fl(h);
            const d = (n - 2 - 22 * morph) / 3.2;
            gain[h] = std.math.pow(f32, n, -(1.8 - (0.15 + 0.85 * morph) * 0.95)) * (if (h & 1 == 1) 1 else 1 - odd) * (0.35 + 1.15 * @exp(-0.5 * d * d));
            norm += @abs(gain[h]);
        }
        for (frame, 0..) |*x, i| {
            const phase = m.tau * m.fl(i) / cycle;
            var sum = @sin(phase);
            for (2..last + 1) |h| sum += gain[h] * @sin(phase * m.fl(h) + morph * m.fl(h) * 0.13);
            x.* = m.tanh(sum / norm * (0.95 + 1.8 * morph));
        }
    }
    ready = true;
}

const Grain = struct {
    frame: u8 = 0,
    window: Window = .hann,
    at: f32 = 0,
    step: f32 = 0,
    age: u32 = 0,
    length: u32 = 0,
    gain: Pair = undefined,
    /// A grain of your own sound counts `at` from here, in its frames.
    from: f64 = 0,
    source_kind: enum { builtin, clip, live } = .builtin,
};
const Mode = struct {
    b0: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    gain: Pair = @splat(0),
    z1: Pair = @splat(0),
    z2: Pair = @splat(0),
};

grains: [max_grains]Grain = @splat(.{}),
/// Keep the original accumulation and stealing order without visiting
/// every idle grain in every voice on every sample.
active: Mask = 0,
modes: [max_modes]Mode = @splat(.{}),
clear_modes: bool = false,
seed: u32 = 0x6d2b79f5,
due: f32 = 0,
place: f32 = 0.5,
/// The position setting that `place` last took account of.
known: f32 = 0.5,
left: u32 = 0,
velocity: f32 = 1,

/// A stolen voice must not carry its previous cloud or resonances into
/// the next key. The next tune initializes the resonator histories.
pub fn clear(v: *Granular) void {
    v.active = 0;
    v.clear_modes = true;
    v.left = 0;
    v.due = 0;
}

pub fn restart(v: *Granular, p: *const Params, note: i32, velocity: f32, hz: f32, rate: f32) void {
    v.seed = 0x6d2b79f5 ^ @as(u32, @bitCast(note +% 1)) *% 747796405;
    v.place = m.clamp(p.position, 0, 1);
    v.known = p.position;
    v.due = 0;
    v.velocity = velocity;
    v.left = @intFromFloat(m.clamp(@round(4 + p.density * 0.06), 1, 48));
    if (p.trigger == .burst) v.add(p, hz, rate);
}
pub fn release(v: *Granular) void {
    v.left = 0;
}
/// The settings or the pitch changed. Tunes the resonators.
pub fn tune(v: *Granular, p: *const Params, hz: f32, rate: f32) void {
    const shift = m.wrap(p.position - v.known + 0.5) - 0.5;
    if (shift != 0) v.place = m.wrap(v.place + shift);
    v.known = p.position;
    for (&v.modes) |*o| {
        o.gain = m.both(0);
        if (v.clear_modes) {
            o.z1 = m.both(0);
            o.z2 = m.both(0);
        }
    }
    v.clear_modes = false;
    if (p.body == .off or p.body_mix <= 0.0001) return;
    const count = std.math.clamp(p.body_modes, 4, max_modes);
    const root = m.clamp(m.clamp(hz, 1, 20000) * m.octaves((0.5 - p.body_size) * 2.2), 20, rate * 0.22);
    for (v.modes[0..count], 0..) |*o, i| {
        const n = m.fl(i);
        const f = root * ratio(p.body, i) * (1 + p.body_inharmonic * 0.018 * n * n);
        if (f >= rate * 0.47) continue;
        const w = m.tau * f / rate;
        const q = m.clamp((3 + p.body_decay * 80) / ((0.2 + p.body_damping * 2.8) * (1 + n * 0.08)), 0.7, 120);
        const alpha = @sin(w) / (2 * q);
        o.b0 = alpha / (1 + alpha);
        o.a1 = -2 * @cos(w) / (1 + alpha);
        o.a2 = (1 - alpha) / (1 + alpha);
        const gain = std.math.pow(f32, 1 - n / m.fl(count), 0.35 + (1 - p.body_bright) * 3.5) / @sqrt(n + 1);
        const side: f32 = if (i & 1 == 0) -1 else 1;
        o.gain = m.pan(side * p.body_spread * (n + 1) / m.fl(count)) * m.both(gain);
    }
}
fn ratio(body: Body, i: usize) f32 {
    const list: [8]f32 = switch (body) {
        .glass => .{ 1, 2.31, 3.76, 5.43, 7.08, 9.22, 12.6, 16.9 },
        .metal => .{ 1, 1.59, 2.14, 2.92, 3.89, 5.41, 7.12, 9.53 },
        .wood => .{ 1, 2.76, 5.40, 8.93, 13.34, 18.64, 24.82, 31.89 },
        .plate => .{ 1, 1.42, 2.07, 2.81, 3.55, 4.68, 5.92, 7.31 },
        .drum => .{ 1, 1.63, 2.14, 2.30, 2.65, 2.92, 3.16, 3.60 },
        .pipe => .{ 1, 3, 5, 7, 9, 11, 13, 15 },
        .alien => .{ 1, 1.27, 1.91, 2.73, 4.19, 6.08, 9.77, 14.2 },
        .off, .string => return m.fl(i + 1),
    };
    return list[i % 8] * m.octaves(m.fl(i / 8));
}
fn add(v: *Granular, p: *const Params, hz: f32, rate: f32) void {
    var next: usize = @ctz(~v.active);
    if (next == max_grains) {
        next = 0;
        for (&v.grains, 0..) |*g, i| {
            if (g.age > v.grains[next].age) next = i;
        }
    }
    v.active |= @as(Mask, 1) << @intCast(next);
    const slot = &v.grains[next];
    const home = m.wrap(v.place + (m.wrap(p.position - v.place + 0.5) - 0.5) * p.freeze);
    const at = m.clamp(m.wrap(home + m.bipolar(&v.seed) * p.spray * p.spray * 0.35), 0, 0.999999);
    const stretch = m.clamp(1 + m.bipolar(&v.seed) * p.jitter * 0.75, 0.2, 2);
    const shift = p.pitch + m.bipolar(&v.seed) * (p.cloud + p.jitter * 4);
    var step = m.clamp(hz * m.semitones(shift), 1, 20000) * cycle / rate;
    const back = m.unit(&v.seed) < p.reverse;
    var length: u32 = @intFromFloat(m.clamp(@round(p.size_ms * 0.001 * rate * stretch), 8, rate * 1.5));
    var from: f64 = 0;
    if (p.mine) |c| {
        // As fast as brings its note to the one that is played.
        step = m.clamp(hz * m.semitones(shift) / c.root, 0.03, 32) * @as(f32, @floatFromInt(c.rate)) / rate;
        const last: f64 = @floatFromInt(c.data.len - 1);
        const travel = @as(f64, step) * m.fl(length);
        // The whole grain lies in the sound, if the sound is long enough.
        from = std.math.clamp(@as(f64, at) * last, 0, @max(0, last - travel));
        if (back) from = @min(last, from + travel);
    } else if (p.live) |l| {
        step = m.clamp(hz * m.semitones(shift) / Clip.middle, 0.03, 32);
        // Relative to the moving write head the read cursor advances by
        // step - 1. Keep the full window (both interpolation taps) inside
        // valid history, for reverse, unison and transposed grains.
        const relative: f64 = (if (back) -step else step) - 1;
        if (@abs(relative) * m.fl(length) > Live.size - 4)
            length = @intFromFloat((Live.size - 4) / @abs(relative));
        const travel = relative * m.fl(length);
        const oldest = -@as(f64, Live.size - 2) - @min(0, travel);
        const newest = -2 - @max(0, travel);
        from = @as(f64, @floatFromInt(l.head % Live.size)) + oldest + at * (newest - oldest);
    }
    slot.* = .{
        .frame = @intFromFloat(@round(at * (frames - 1))),
        .window = p.window,
        .at = if (back and p.mine == null) cycle - 1 else 0,
        .step = if (back) -step else step,
        .length = length,
        .from = from,
        .source_kind = if (p.mine != null) .clip else if (p.live != null) .live else .builtin,
        .gain = m.pan(m.clamp(m.bipolar(&v.seed) * p.width, -1, 1)) * m.both(0.6 + 0.4 * v.velocity),
    };
}
fn envelope(w: Window, p: f32) f32 {
    return switch (w) {
        .hann => 0.5 - 0.5 * @cos(m.tau * p),
        .triangle => 1 - @abs(p * 2 - 1),
        .gauss => @exp(-0.5 * ((p - 0.5) * 5.5) * ((p - 0.5) * 5.5)),
        .tukey => blk: {
            const a = 0.45;
            const edge = @min(p, 1 - p);
            break :blk if (edge < a * 0.5) 0.5 * (1 + @cos(m.pi * (2 * edge / a - 1))) else 1;
        },
        .square => 1,
        .swell => p * p * @sqrt(p),
        .decay => (1 - p) * (1 - p) * @sqrt(1 - p),
    };
}
pub fn tick(v: *Granular, p: *const Params, hz: f32, rate: f32) Pair {
    const slow = 1 - m.clamp(p.freeze, 0, 1);
    if (slow > 0.001) v.place = m.wrap(v.place + p.scan * 0.75 * slow * slow / rate);
    if (p.trigger == .burst) {
        if (v.left > 0) {
            v.due += m.clamp(p.density * 2, 10, 900) / rate;
            if (v.due >= 1) {
                v.due -= 1;
                v.add(p, hz, rate);
                v.left -= 1;
            }
        }
    } else {
        const speed = if (p.trigger == .audio) m.clamp(hz * (0.25 + p.density / 1200), 20, 1200) else p.density;
        v.due += speed * m.clamp(1 + m.bipolar(&v.seed) * p.jitter * 0.65, 0.1, 2) / rate;
        while (v.due >= 1) {
            v.due -= 1;
            v.add(p, hz, rate);
        }
    }
    var out = m.both(0);
    var bits = v.active;
    while (bits != 0) : (bits &= bits - 1) {
        const index = @ctz(bits);
        const g = &v.grains[index];
        var x: f32 = 0;
        if (g.source_kind == .live) {
            if (p.live) |l| x = l.read(g.from + @as(f64, g.step) * m.fl(g.age));
        } else if (g.source_kind == .clip) {
            if (p.mine) |c| {
                const where = g.from + g.at;
                if (where >= 0 and where < @as(f64, @floatFromInt(c.data.len - 1))) {
                    const i: usize = @intFromFloat(where);
                    x = m.lerp(@floatFromInt(c.data[i]), @floatFromInt(c.data[i + 1]), @floatCast(where - @floor(where))) / 32768;
                }
            }
            g.at += g.step;
        } else {
            const from = &source[g.frame];
            const i: usize = @intFromFloat(g.at);
            x = m.lerp(from[i], from[(i + 1) % cycle], g.at - m.fl(i));
            g.at += g.step;
            g.at -= cycle * @floor(g.at / cycle);
            if (g.at >= cycle) g.at = 0;
        }
        out += g.gain * m.both(x * envelope(g.window, m.fl(g.age) / m.fl(g.length)));
        g.age += 1;
        if (g.age >= g.length) v.active &= ~(@as(Mask, 1) << index);
    }
    out *= m.both(1 / @sqrt(@as(f32, max_grains * 0.12)));
    if (v.clear_modes or p.body == .off or p.body_mix <= 0.0001) return out;
    const count = std.math.clamp(p.body_modes, 4, max_modes);
    const x = out * m.both(0.1 + p.body_excite * 1.9);
    var ring = m.both(0);
    for (v.modes[0..count]) |*o| {
        if (@reduce(.Add, o.gain) == 0) continue;
        const y = m.both(o.b0) * x + o.z1;
        o.z1 = o.z2 - m.both(o.a1) * y;
        o.z2 = -m.both(o.b0) * x - m.both(o.a2) * y;
        ring += y * o.gain;
    }
    ring *= m.both(3 / @sqrt(m.fl(count)));
    return out + (Pair{ m.tanh(ring[0]), m.tanh(ring[1]) } - out) * m.both(p.body_mix);
}

test "live grains interpolate across wrap without overtaking the writer or reading overwritten samples" {
    // A ramp continues unbroken across the ring. Catch either end of
    // history and the output jumps a full unit from the expected value.
    const head = 31;
    var ring: [Live.size]f32 = undefined;
    var v = Granular{};
    for ([_]f32{ 0.4, 1, 1.5, 32 }) |speed| {
        for ([_]f32{ 0, 1 }) |reverse| {
            for (1..Live.size + 1) |age| ring[(head + Live.size - age) % Live.size] = -m.fl(age) / Live.size;
            var p = Params{
                .live = .{ .data = &ring, .head = head },
                .trigger = .burst,
                .size_ms = 1500,
                .window = .square,
                .jitter = 0,
                .reverse = reverse,
            };
            const hz = Clip.middle * speed;
            v.restart(&p, 60, 1, hz, 48000);
            v.release();
            const g = v.grains[0];
            try std.testing.expectApproxEqAbs(if (reverse == 1) -speed else speed, g.step, 1e-6);
            try std.testing.expect(g.length > 400);
            for (0..g.length) |i| {
                const y = v.tick(&p, hz, 48000);
                const at = g.from + @as(f64, g.step) * m.fl(i);
                const x: f32 = @floatCast((at - head) / Live.size);
                inline for (0..2) |side| try std.testing.expectApproxEqAbs(g.gain[side] * x / @sqrt(@as(f32, max_grains * 0.12)), y[side], 1e-6);
                ring[p.live.?.head] = m.fl(i) / Live.size;
                p.live.?.head = (p.live.?.head + 1) % Live.size;
            }
            try std.testing.expectEqual(@as(Mask, 0), v.active);
        }
    }
}

test "a full grain pool steals the oldest grain and a stolen voice drops all grains" {
    var v: Granular = undefined;
    v.clear();
    const p = Params{ .trigger = .burst };
    v.restart(&p, 60, 1, 220, 44100);
    for (1..max_grains) |_| v.add(&p, 220, 44100);
    try std.testing.expectEqual(max_grains, @popCount(v.active));
    v.grains[max_grains - 2].age = 700;
    v.grains[1].age = 100;
    v.add(&p, 220, 44100);
    try std.testing.expectEqual(0, v.grains[max_grains - 2].age);
    try std.testing.expectEqual(100, v.grains[1].age);
    v.clear();
    try std.testing.expectEqual(m.both(0), v.tick(&p, 220, 44100));
}
