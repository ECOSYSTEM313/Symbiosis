//! MegaParsec's stereo output section. Two filters feed two delays. The
//! wet-only delay send and stereo mix excite six coupled feedback nodes.
//! Parameters are prepared per segment. The audio path never allocates.
const std = @import("std");
const Self = @This();
const Stereo = [2]f32;
const zero: Stereo = .{ 0, 0 };
const pi = std.math.pi;

pub const mode_names = [_][]const u8{ "Off", "LP 12", "LP 24", "HP 12", "HP 24", "Band", "Notch", "Peak", "Low shelf", "High shelf", "Morph" };
pub const routing_names = [_][]const u8{ "Series", "Parallel", "A only", "B only" };
pub const delay_names = [_][]const u8{ "Off", "Series", "Parallel", "A only", "B only", "Ping pong" };
pub const sync_names = [_][]const u8{ "Free", "1/64", "1/32", "1/16", "1/8T", "1/8", "1/8D", "1/4T", "1/4", "1/4D", "1/2", "1/2D", "1 bar", "2 bars" };
pub const sync_beats = [_]f32{ 0, 0.0625, 0.125, 0.25, 1.0 / 3.0, 0.5, 0.75, 2.0 / 3.0, 1, 1.5, 2, 3, 4, 8 };
pub const macro_names = [_][]const u8{ "Orbit", "Bloom", "Glimmer", "Smear", "Comb", "Drift", "Spray", "Trail" };
pub const node_names = [_][]const u8{ "L", "R", "BBD", "FM", "MOD", "FX" };

pub const Filter = struct {
    mode: u8 = 0,
    cutoff: f32 = 20000,
    resonance: f32 = 0,
    drive: f32 = 0,
    mix: f32 = 1,
    morph: f32 = 0.5,
};
pub const Delay = struct {
    time_ms: f32 = 375,
    /// Zero chooses free time. Positive values count quarter notes.
    beats: f32 = 0,
    feedback: f32 = 0.28,
    tone: f32 = 0.6,
    mix: f32 = 0,
    pan: f32 = 0,
    gate: f32 = 0,
};
pub const Params = struct {
    filters: [2]Filter = .{ .{}, .{} },
    routing: u8 = 0,
    blend: f32 = 0.5,
    delay_mode: u8 = 0,
    delays: [2]Delay = .{ .{ .pan = -0.2 }, .{ .time_ms = 565, .feedback = 0.34, .tone = 0.52, .pan = 0.2 } },
    send: f32 = 0,
    energy: f32 = 0,
    drive: f32 = 0.15,
    tone: f32 = 0.65,
    /// matrix[source][destination], signed amounts in -1..1.
    matrix: [6][6]f32 = @splat(@splat(0)),
    macros: [8]f32 = @splat(0),
};

fn valid(v: f32, lo: f32, hi: f32, fallback: f32) f32 {
    return if (std.math.isFinite(v)) std.math.clamp(v, lo, hi) else fallback;
}
fn unit(v: f32) f32 {
    return valid(v, 0, 1, 0);
}
fn clean(v: f32) f32 {
    return if (@abs(v) < 1e-20) 0 else valid(v, -8, 8, 0);
}
fn level(v: Stereo) f32 {
    return @max(@abs(v[0]), @abs(v[1]));
}
fn lerp(a: f32, b: f32, by: f32) f32 {
    return a + by * (b - a);
}
fn mix(a: Stereo, b: Stereo, by: f32) Stereo {
    return .{ lerp(a[0], b[0], by), lerp(a[1], b[1], by) };
}
/// Bounded odd soft clip with unity slope at zero and zero slope at +/-3.
fn soft(v: f32) f32 {
    const x = std.math.clamp(v, -3, 3);
    return x * (27 + x * x) / (27 + 9 * x * x);
}
fn slew(rate: f32, seconds: f32) f32 {
    return 1 - @exp(-1.0 / (rate * seconds));
}
fn lowpass(rate: f32, hz: f32) f32 {
    return 1 - @exp(-2.0 * pi * hz / rate);
}
fn warp(rate: f32, hz: f32) f32 {
    return @tan(pi * valid(hz, 10, 0.45 * rate, 0.25 * rate) / rate);
}

const SVF = struct {
    one: f32 = 0,
    two: f32 = 0,
    const Result = struct { lp: f32, bp: f32, hp: f32 };

    fn tick(f: *SVF, x: f32, g: f32, k: f32, inv: f32) Result {
        const bp = (f.one + g * (x - f.two)) * inv;
        const lp = f.two + g * bp;
        f.one = clean(2 * bp - f.one);
        f.two = clean(2 * lp - f.two);
        return .{ .lp = lp, .bp = bp, .hp = x - k * bp - lp };
    }
};
const FilterState = struct {
    const Values = struct { g: f32, k: f32, drive: f32, wet: f32, morph: f32 };
    target: Values = undefined,
    now: Values = undefined,
    mode: u8 = 0,
    svf: [2][2]SVF = @splat(@splat(.{})),

    fn prepare(f: *FilterState, rate: f32, cfg: Filter) void {
        const mode = if (cfg.mode < mode_names.len) cfg.mode else 0;
        if (mode == 0) {
            f.mode = 0;
            return;
        }
        // Reduce peak gain for the cascaded 24 dB/octave modes.
        const depth: f32 = if (mode == 2 or mode == 4) 1.07 else 1.30;
        f.target = .{
            .g = warp(rate, cfg.cutoff),
            .k = 1.4142 - depth * unit(cfg.resonance),
            .drive = unit(cfg.drive),
            .wet = unit(cfg.mix),
            .morph = unit(cfg.morph),
        };
        if (mode != f.mode) {
            f.mode = mode;
            f.now = f.target;
            f.svf = @splat(@splat(.{}));
        }
    }
    fn tick(f: *FilterState, input: Stereo, step: f32) Stereo {
        if (f.mode == 0) return input;
        inline for (@typeInfo(Values).@"struct".field_names) |v| {
            const field = &@field(f.now, v);
            field.* = lerp(field.*, @field(f.target, v), step);
        }
        const p = f.now;
        const inv = 1 / (1 + p.g * (p.g + p.k));
        var out: Stereo = undefined;
        for (input, &out, &f.svf) |raw, *y, *state| {
            const driven = if (p.drive > 1e-5) lerp(raw, soft(raw * (1 + p.drive * 4)), @min(1, 8 * p.drive)) else raw;
            const v = state[0].tick(driven, p.g, p.k, inv);
            const full = switch (f.mode) {
                1 => v.lp,
                2 => state[1].tick(v.lp, p.g, p.k, inv).lp,
                3 => v.hp,
                4 => state[1].tick(v.hp, p.g, p.k, inv).hp,
                5 => v.bp,
                6 => v.hp + v.lp,
                7 => driven + v.bp * (0.45 + 2 * p.drive),
                8 => driven + v.lp * (0.45 + 2 * p.drive),
                9 => driven + v.hp * (0.45 + 2 * p.drive),
                10 => if (p.morph < 0.5) lerp(v.lp, v.bp, 2 * p.morph) else lerp(v.bp, v.hp, 2 * p.morph - 1),
                else => raw,
            };
            y.* = clean(lerp(raw, full, p.wet));
        }
        return out;
    }
};

// Each line has 4.1 s at a storage rate of up to 48 kHz. At higher device
// rates, average frames on write and interpolate on read. The delay time is
// always in device frames, including the centroid of each decimated cell.
const capacity = 196808;
const Ring = [capacity]Stereo;
const Echo = struct {
    const Values = struct {
        feedback: f32,
        pole: f32,
        wet: f32,
        gate: f32,
        release: f32,
        left: f32,
        right: f32,
    };
    const Output = struct { mix: Stereo, send: Stereo };
    target: Values = undefined,
    now: Values = undefined,
    frames: f64 = 0,
    goal: f64 = 0,
    head: usize = 0,
    valid_frames: usize = 0,
    phase: usize = 0,
    sum: Stereo = zero,
    damped: Stereo = zero,
    envelope: f32 = 0,
    remaining: usize = 0,

    fn prepare(e: *Echo, rate: f32, bpm: f32, p: Delay) void {
        const pan = valid(p.pan, -1, 1, 0);
        const gate = unit(p.gate);
        e.target = .{
            .feedback = @min(0.96, unit(p.feedback)),
            .pole = lowpass(rate, 180 * @exp2(6.5698556 * unit(p.tone))),
            .wet = unit(p.mix),
            .gate = gate,
            .release = slew(rate, lerp(0.72, 0.035, gate)),
            .left = @sqrt((1 - pan) * 0.5),
            .right = @sqrt((1 + pan) * 0.5),
        };
        const beats = valid(p.beats, 0, 32, 0);
        const seconds = if (beats > 0) @min(4.1, 60 * beats / bpm) else 0.001 * valid(p.time_ms, 1, 4000, 375);
        e.goal = @round(@as(f64, seconds) * rate * 1000.0) / 1000.0;
        if (e.frames == 0) {
            e.frames = e.goal;
            e.now = e.target;
        }
    }
    fn past(e: *const Echo, ring: *const Ring, distance: usize) Stereo {
        if (distance > e.valid_frames) return zero;
        return ring[if (e.head < distance) e.head + capacity - distance else e.head - distance];
    }
    fn tick(e: *Echo, ring: *Ring, s: *const State, input: Stereo, ping: bool) Output {
        if (e.frames == 0) return .{ .mix = input, .send = zero };
        e.frames += s.time_slew * (e.goal - e.frames);
        inline for (@typeInfo(Values).@"struct".field_names) |v| {
            const field = &@field(e.now, v);
            field.* = lerp(field.*, @field(e.target, v), s.slew);
        }
        const p = e.now;
        const age = @max(1, (e.frames - @as(f64, @floatFromInt(e.phase)) + s.center) * s.stride_inv);
        const d: usize = @intFromFloat(age);
        const raw = mix(e.past(ring, d), e.past(ring, d + 1), @floatCast(age - @as(f64, @floatFromInt(d))));
        const env = @min(1, (@abs(input[0]) + @abs(input[1])) * 1.7);
        e.envelope = clean(lerp(e.envelope, env, if (env > e.envelope) s.attack else p.release));
        const closed = p.gate * (1 - e.envelope);
        const fb = p.feedback * (1 - 0.7 * closed);
        for (0..2) |i| e.damped[i] = clean(lerp(e.damped[i], raw[i], p.pole));
        const wet: Stereo = .{ e.damped[0] * p.left * (1 - closed), e.damped[1] * p.right * (1 - closed) };
        for (0..2) |i| e.sum[i] += soft(input[i] + e.damped[if (ping) 1 - i else i] * fb);
        e.phase += 1;
        e.remaining -|= 1;
        if (e.phase == s.stride) {
            const gain: f32 = @floatCast(s.stride_inv);
            const frame: Stereo = .{ gain * e.sum[0], gain * e.sum[1] };
            if (level(frame) > 1e-6) e.remaining = @as(usize, @intFromFloat(@ceil(@max(e.frames, e.goal)))) + 2 * s.stride;
            ring[e.head] = frame;
            e.head = if (e.head + 1 == capacity) 0 else e.head + 1;
            e.valid_frames = @min(capacity, e.valid_frames + 1);
            e.phase = 0;
            e.sum = zero;
        }
        return .{ .mix = mix(input, wet, p.wet), .send = wet };
    }
};

const Matrix = struct {
    const Routes = [6][6]f32;
    const Knobs = struct { gain: f32 = 0, drive: f32 = 0, feed: f32 = 0, send: f32 = 0 };
    targets: Routes = @splat(@splat(0)),
    routes: Routes = @splat(@splat(0)),
    target: Knobs = .{},
    now: Knobs = .{},
    macros: [8]f32 = @splat(0),
    state: [6]f32 = @splat(0),
    bias: [6]f32 = @splat(0),
    input_lp: Stereo = zero,
    envelope: f32 = 0,
    drift_phase: f32 = 0,
    attack: f32 = 0,
    dc: f32 = 0,
    noise: u32 = 0x8f3d5a1b,

    fn prepare(m: *Matrix, rate: f32, p: *const Params) void {
        const energy = unit(p.energy);
        if (energy == 0 and m.now.gain == 0) return;
        for (&m.macros, p.macros) |*dest, v| dest.* = unit(v);
        const orbit, const bloom, const glimmer, const smear, const comb, _, const spray, const trail = m.macros;
        const tone = unit(unit(p.tone) + glimmer * 0.22 - smear * 0.34 - trail * 0.10);
        m.target = .{
            .gain = energy,
            .drive = unit(p.drive),
            .feed = lowpass(rate, 60 * @exp2(7.78136 * tone)),
            .send = unit(p.send),
        };
        m.dc = lowpass(rate, 12);
        m.attack = slew(rate, 0.065);
        for (p.matrix, 0..) |row, from| {
            for (row, 0..) |weight, to| m.targets[from][to] = valid(weight, -0.95, 0.95, 0);
        }
        // Stereo orbit and bloom shape the main returns. The other nodes
        // represent the modal sum, FM sideband, and low-passed MOD/FX feeds.
        const a = &m.targets;
        a[0][0] += bloom * 0.22 + trail * 0.18 - comb * 0.20 - orbit * 0.08;
        a[1][1] += bloom * 0.22 + trail * 0.18 - comb * 0.18 + orbit * 0.08;
        a[0][1] += -0.12 - orbit * 0.72 + smear * 0.16 - comb * 0.10;
        a[1][0] += 0.12 + orbit * 0.72 + smear * 0.16 + comb * 0.10;
        a[2][4] += bloom * 0.28;
        a[4][2] += bloom * 0.16 + spray * 0.16;
        a[4][5] += glimmer * 0.32;
        a[3][4] += glimmer * 0.18;
        a[2][5] += smear * 0.22;
        a[5][2] += smear * 0.16;
        a[0][2] += comb * 0.18;
        a[1][2] -= comb * 0.18;
        a[3][5] += spray * 0.22;
        a[5][0] += trail * 0.22;
        a[5][1] += trail * 0.22;

        // Limit the incoming absolute sum even for six routes at maximum.
        // Slewing between any two valid columns preserves the same bound.
        const strength = (0.22 + 0.74 * m.target.drive) * (1 + bloom * 0.30 + trail * 0.24);
        for (0..6) |to| {
            var total: f32 = 0;
            for (a) |*row| total += @abs(row[to]);
            const gain = energy * @min(strength, 0.90 / @max(total, 0.001));
            for (a) |*row| row[to] *= gain;
        }
        if (m.now.gain == 0) {
            m.now = m.target;
            m.routes = m.targets;
        }
    }
    fn random(m: *Matrix) f32 {
        m.noise = m.noise *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(m.noise >> 8)) * (2.0 / 16777216.0) - 1;
    }
    fn tick(m: *Matrix, s: *const State, input: Stereo, send: Stereo) Stereo {
        if (m.now.gain == 0) return input;
        inline for (@typeInfo(Knobs).@"struct".field_names) |v| {
            const field = &@field(m.now, v);
            field.* = lerp(field.*, @field(m.target, v), s.slew);
        }
        if (m.now.gain < 1e-6 and m.target.gain == 0) {
            m.* = .{};
            return input;
        }
        const p = m.now;
        _, const bloom, const glimmer, const smear, const comb, const drift, const spray, const trail = m.macros;
        m.drift_phase += (0.025 + drift * 0.22) / s.rate;
        if (m.drift_phase >= 1) m.drift_phase -= 1;
        const movement = if (drift > 0) 0.22 * drift * @sin(2 * pi * m.drift_phase) else 0;
        const scale = p.send * (1 + trail * 0.90 + bloom * 0.34);
        const l = input[0] + lerp(send[0], send[1], smear * 0.46) * scale;
        const r = input[1] + lerp(send[1], send[0], smear * 0.46) * scale;
        m.input_lp[0] = clean(lerp(m.input_lp[0], l, p.feed));
        m.input_lp[1] = clean(lerp(m.input_lp[1], r, p.feed));
        m.envelope = @max(@abs(l), @abs(r), clean(m.envelope * (1 - m.attack)));
        // Spray follows the sound so an empty rack cannot excite itself.
        const mist = spray * @min(1, 3 * m.envelope);
        const seeds = [6]f32{ l * (1 + movement), r * (1 - movement), 0.5 * (l + r), l - r, m.input_lp[0] + m.random() * mist * 0.1, m.input_lp[1] + m.random() * mist * 0.1 };
        var sums: [6]f32 = @splat(0);
        // The whole matrix reads the previous sample before any node updates.
        for (m.state, &m.routes, &m.targets) |prev, *row, *target| {
            for (row, target, &sums) |*w, goal, *acc| {
                w.* = lerp(w.*, goal, s.slew);
                acc.* += prev * w.*;
            }
        }
        const excite = (0.16 + bloom * 0.035 + trail * 0.025) * (1 + p.drive * 1.75);
        for (&m.state, &m.bias, seeds, sums) |*node, *dc, seed, sum| {
            const signal = soft(seed * excite + sum);
            dc.* = clean(lerp(dc.*, signal, m.dc));
            node.* = clean(lerp(node.*, signal - dc.*, p.feed));
        }
        const n = &m.state;
        const node_gain = 1 + trail * 0.48 + bloom * 0.18;
        const odd = (n[0] - n[1]) * comb * 0.14;
        const left = (n[0] * 0.38 + n[2] * 0.22 + n[4] * 0.14) * node_gain + odd + (l - m.input_lp[0]) * 0.06 * glimmer;
        const right = (n[1] * 0.38 + n[3] * 0.22 + n[5] * 0.14) * node_gain - odd + (r - m.input_lp[1]) * 0.06 * glimmer;
        return mix(input, .{ soft(l + left), soft(r + right) }, p.gain);
    }
};

const State = struct {
    rate: f32 = 0,
    slew: f32 = 0,
    time_slew: f32 = 0,
    attack: f32 = 0,
    filter_slew: f32 = 0,
    stride: usize = 1,
    stride_inv: f64 = 1,
    center: f64 = 0,
    filters: [2]FilterState = .{ .{}, .{} },
    blend: f32 = 0.5,
    routing: u8 = 0,
    delay_mode: u8 = 0,
    echoes: [2]Echo = .{ .{}, .{} },
    network: Matrix = .{},
    hold: u32 = 0,
};
state: State = .{},
history: [2]Ring = undefined,

/// History is invalidated by its count. No multi-megabyte buffer clearing.
pub fn reset(b: *Self) void {
    b.state = .{};
}
pub fn prepare(b: *Self, sample_rate: f32, tempo: f32, p: *const Params) void {
    const rate = valid(sample_rate, 8000, 768000, 48000);
    const s = &b.state;
    if (rate != s.rate) {
        b.reset();
        s.rate = rate;
        s.slew = slew(rate, 0.018);
        s.time_slew = slew(rate, 0.045);
        s.attack = slew(rate, 0.004);
        s.filter_slew = slew(rate, 0.002);
        s.stride = @intFromFloat(@ceil(rate / 48000));
        s.stride_inv = 1 / @as(f64, @floatFromInt(s.stride));
        s.center = @as(f64, @floatFromInt(s.stride - 1)) * 0.5;
    }
    s.routing = if (p.routing < routing_names.len) p.routing else 0;
    s.blend = unit(p.blend);
    for (&s.filters, p.filters, 0..) |*f, target, k| {
        if ((s.routing == 2 and k == 1) or (s.routing == 3 and k == 0)) {
            f.mode = 0;
        } else {
            f.prepare(rate, target);
        }
    }
    const mode = if (p.delay_mode < delay_names.len) p.delay_mode else 0;
    if (mode == 0 and s.delay_mode != 0) s.echoes = .{ .{}, .{} };
    s.delay_mode = mode;
    if (mode != 0) {
        const bpm = valid(tempo, 20, 300, 120);
        // A hidden line still contributes its pre-mix signal to a live
        // matrix send. Otherwise retire it so a muted four-second loop
        // cannot keep the instrument processing after the notes stop.
        const sending = unit(p.send) * unit(p.energy) > 0 or s.network.now.gain * s.network.now.send > 1e-5;
        for (&s.echoes, p.delays, 0..) |*e, params, i| {
            const routed = if (i == 0) mode != 4 else mode != 3;
            if (sending or (routed and (unit(params.mix) > 0 or (e.frames != 0 and e.now.wet > 1e-5)))) {
                e.prepare(rate, bpm, params);
            } else if (e.frames != 0) {
                e.* = .{};
            }
        }
    }
    s.network.prepare(rate, p);
}
/// Update the two filter modulation targets without recalculating the
/// matrix or the delays. The targets are slewed on the audio path.
pub fn cutoffs(b: *Self, hz_a: f32, hz_b: f32) void {
    const s = &b.state;
    for (&s.filters, [2]f32{ hz_a, hz_b }) |*f, hz| {
        if (f.mode != 0) f.target.g = warp(s.rate, hz);
    }
}
pub fn active(b: *const Self) bool {
    return b.state.hold != 0 or b.state.echoes[0].remaining != 0 or b.state.echoes[1].remaining != 0;
}
pub fn tick(b: *Self, input: Stereo) Stereo {
    const s = &b.state;
    const dry: Stereo = .{ clean(input[0]), clean(input[1]) };
    const a = s.filters[0].tick(dry, s.filter_slew);
    const second = s.filters[1].tick(if (s.routing == 0) a else dry, s.filter_slew);
    var output = switch (s.routing) {
        1 => mix(a, second, s.blend),
        2 => a,
        else => second,
    };
    var send = zero;
    if (s.delay_mode != 0) {
        const ping = s.delay_mode == 5;
        const first = s.echoes[0].tick(&b.history[0], s, output, ping);
        const feed = if (s.delay_mode == 1) first.mix else if (ping) Stereo{ output[1], output[0] } else output;
        const other = s.echoes[1].tick(&b.history[1], s, feed, ping);
        output = switch (s.delay_mode) {
            2 => mix(first.mix, other.mix, 0.5),
            3 => first.mix,
            5 => mix(first.mix, .{ other.mix[1], other.mix[0] }, 0.5),
            else => other.mix,
        };
        send = mix(first.send, other.send, 0.5);
    }
    output = s.network.tick(s, output, send);
    if (level(dry) > 1e-6 or level(output) > 1e-6) {
        s.hold = @intFromFloat(0.01 * s.rate);
    } else s.hold -|= 1;
    return output;
}

fn fixture() !*Self {
    const b = try std.testing.allocator.create(Self);
    b.reset();
    return b;
}
test "MegaParsec bus passes a dry signal and invalidates both histories on reset or rate change" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    const stereo: Stereo = .{ 0.35, -0.54 };
    b.prepare(48000, 120, &.{});
    try t.expectEqual(stereo, b.tick(stereo));
    try t.expect(b.active());
    var cfg = Params{ .delay_mode = 2 };
    for (&cfg.delays) |*line| line.* = .{ .time_ms = 10, .mix = 1, .feedback = 0 };
    b.prepare(48000, 120, &cfg);
    _ = b.tick(stereo);
    b.reset();
    try t.expect(!b.active());
    b.prepare(48000, 120, &cfg);
    for (0..500) |_| try t.expectEqual(zero, b.tick(zero));
    _ = b.tick(stereo);
    b.prepare(44100, 120, &cfg);
    for (0..500) |_| try t.expectEqual(zero, b.tick(zero));
    try t.expect(!b.active());
}

test "MegaParsec bus tempo delay keeps fractional time at high rates and alternates repeats" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    for ([_]u32{ 8000, 44100, 48000, 88200, 96000, 192000 }) |rate| {
        b.reset();
        // An eighth note at 120 BPM is 250 ms.
        const tap = rate / 4;
        const d = Delay{ .beats = 0.5, .feedback = 0.6, .mix = 1, .tone = 1 };
        b.prepare(@floatFromInt(rate), 120, &.{ .delay_mode = 5, .delays = .{ d, d } });
        var left: Stereo = zero;
        var right: Stereo = zero;
        for (0..2 * tap + 20) |i| {
            const out = b.tick(if (i < 3) .{ 0.75, 0 } else zero);
            if (i + 8 < tap) {
                try t.expectEqual(zero, out);
                try t.expect(b.active());
            } else if (i < tap + 20) {
                for (0..2) |k| left[k] = @max(left[k], @abs(out[k]));
            } else if (i + 16 >= 2 * tap) {
                for (0..2) |k| right[k] = @max(right[k], @abs(out[k]));
            }
        }
        try t.expect(left[0] > 0.12 and left[1] == 0);
        try t.expect(right[0] == 0 and right[1] > 0.02);
    }
}

test "MegaParsec bus wet-only send drives the matrix even at zero delay mix and gates the tail" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    var peak: [3]f32 = @splat(0);
    for (0..3) |trial| {
        b.reset();
        const d = Delay{ .time_ms = 100, .mix = 0, .feedback = 0, .tone = 1, .gate = if (trial == 2) 1 else 0 };
        b.prepare(8000, 100, &.{ .energy = 0.7, .delay_mode = 2, .send = if (trial == 0) 0 else 1, .delays = .{ d, d } });
        for (0..1800) |i| {
            const y = b.tick(if (i == 0) .{ 0.5, 0.4 } else zero);
            if (i >= 800) peak[trial] = @max(peak[trial], level(y));
        }
        try t.expect(!b.active());
    }
    try t.expect(peak[0] < 1e-5);
    try t.expect(peak[1] > 0.18);
    try t.expect(peak[2] < peak[1] * 0.01);
}

test "MegaParsec bus series, parallel and solo filters with independently modulated cutoffs" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    const low = Filter{ .mode = 2, .cutoff = 140 };
    const high = Filter{ .mode = 4, .cutoff = 4000 };
    var result: [4]f32 = @splat(0);
    for (&result, 0..) |*rms, mode| {
        b.reset();
        b.prepare(48000, 120, &.{ .routing = @intCast(mode), .filters = .{ low, high }, .blend = 0.35 });
        for (0..4800) |i| {
            const a = @sin(@as(f32, @floatFromInt(i)) * (2 * pi * 7200 / 48000.0));
            const out = b.tick(.{ a, 0 });
            try t.expect(out[1] == 0);
            if (i >= 2400) rms.* += out[0] * out[0];
        }
        rms.* = @sqrt(rms.* / 2400);
    }
    try t.expect(result[0] < 0.001 and result[2] < 0.001);
    try t.expect(result[3] > 0.5);
    try t.expectApproxEqAbs(0.35 * result[3], result[1], 0.001);
    b.cutoffs(14000, 16000);
    var high_rms: f32 = 0;
    for (0..4800) |i| {
        const a = @sin(@as(f32, @floatFromInt(i)) * (2 * pi * 7200 / 48000.0));
        const out = b.tick(.{ a, 0 });
        if (i >= 2400) high_rms += out[0] * out[0];
    }
    try t.expect(@sqrt(high_rms / 2400) < 0.04);
}

test "MegaParsec bus a fully connected octagon rejects bad controls and settles without new excitation" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    const bad = std.math.nan(f32);
    const inf = std.math.inf(f32);
    var p = Params{ .energy = 1, .tone = 0, .drive = 1, .macros = @splat(1), .matrix = @splat(@splat(1)) };
    b.prepare(bad, bad, &p);
    for (0..1024) |_| try t.expectEqual(zero, b.tick(.{ bad, inf }));
    try t.expect(!b.active());
    for (0..6) |j| {
        var gain: f32 = 0;
        for (b.state.network.routes) |row| gain += @abs(row[j]);
        try t.expect(gain < 0.901);
    }
    for (0..80000) |i| {
        if (i == 1024) {
            p.matrix[3][1] = bad;
            p.matrix[0][3] = inf;
            p.tone = 1;
            b.prepare(48000, 120, &p);
        }
        const out = b.tick(if (i < 3000) .{ 2.0, -1.6 } else zero);
        for (out) |v| try t.expect(std.math.isFinite(v) and @abs(v) <= 1);
    }
    try t.expect(!b.active());
}

test "MegaParsec bus filter modes and delay automation stay finite at extreme settings" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    var cfg = Params{ .energy = 0.3, .tone = 0.9, .drive = 1, .send = 1 };
    for (1..mode_names.len) |mode| {
        cfg.filters = @splat(.{ .mode = @intCast(mode), .cutoff = 20000, .resonance = 1, .drive = 1 });
        cfg.delay_mode = @intCast(1 + mode % 5);
        cfg.delays = @splat(.{ .time_ms = if (mode % 2 == 0) 1 else 4000, .feedback = 1, .mix = 0.5, .tone = 1 });
        b.prepare(8000, 200, &cfg);
        for (0..1300) |i| {
            if (i % 31 == 0) b.cutoffs(if (i % 2 == 0) 19000 else 25, if (i % 2 == 0) 25 else 19000);
            const out = b.tick(.{ 0.9, if (i % 2 == 0) -0.1 else 0.8 });
            for (out) |v| try t.expect(std.math.isFinite(v) and @abs(v) <= 8);
        }
    }
}

test "MegaParsec bus never keeps a silent instrument awake for an unused long delay" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    const hidden = Delay{ .mix = 1, .time_ms = 4000, .feedback = 0.96 };
    b.prepare(48000, 120, &.{ .delay_mode = 3, .delays = .{ .{ .mix = 0 }, hidden } });
    const sample: Stereo = .{ 0.3, 0.2 };
    try t.expectEqual(sample, b.tick(sample));
    for (0..1000) |_| try t.expectEqual(zero, b.tick(zero));
    try t.expect(!b.active());
}

test "MegaParsec bus all 36 signed feedback cells contribute and are invariant to segment boundaries" {
    const t = std.testing;
    const b = try fixture();
    defer t.allocator.destroy(b);
    var cfg = Params{ .drive = 0.8, .tone = 0.73, .energy = 1, .macros = .{ 0.15, 0.1, 0.3, 0.12, 0.2, 0.08, 0.1, 0.4 } };
    for (&cfg.matrix) |*row| {
        for (row) |*amount| {
            var reference: [48]Stereo = undefined;
            for (0..3) |version| {
                b.reset();
                amount.* = if (version == 2) -0.8 else 0.8;
                b.prepare(48000, 120, &cfg);
                var gap: f32 = 0;
                for (0..48) |i| {
                    if (version == 1 and i % 3 == 0) b.prepare(48000, 120, &cfg);
                    const out = b.tick(if (i == 0) .{ 0.64, -0.13 } else zero);
                    if (version == 0) {
                        reference[i] = out;
                    } else {
                        for (0..2) |k| gap += @abs(out[k] - reference[i][k]);
                    }
                }
                if (version == 1) try t.expectEqual(0, gap);
                if (version == 2) try t.expect(gap > 1e-5);
            }
            amount.* = 0;
        }
    }
}
