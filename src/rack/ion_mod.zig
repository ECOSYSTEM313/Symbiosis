//! Ion P8 voice modulation. Each card owns its clocks and capacitor voltages.
//! Time advances by the actual render span, including a partial control tick.
const std = @import("std");
const Self = @This();

pub const shapes = [_][]const u8{ "Sine", "Triangle", "Saw", "Square", "S & H" };
pub const sync_labels = [_][]const u8{ "Free", "1/32", "1/16T", "1/16", "1/8T", "1/8", "1/4", "1/2", "1 bar", "2 bars", "4 bars" };
pub const motion_labels = [_][]const u8{"Off"} ++ sync_labels[1..].*;
// A beat is a quarter note. Index zero means free running for LFOs, off for motion.
pub const sync_beats = [_]f64{ 0, 0.125, 1.0 / 6.0, 0.25, 1.0 / 3.0, 0.5, 1, 2, 4, 8, 16 };

pub const Env = struct {
    // Segment times in ms. Sustain is a voltage share. Positive curvature
    // follows RC charging and discharging, negative curvature reverses it.
    delay: f32 = 0,
    attack: f32 = 6,
    hold: f32 = 0,
    decay: f32 = 230,
    sustain: f32 = 0.76,
    release: f32 = 240,
    curve: f32 = 0.5,
    loop: bool = false,
};
pub const Lfo = struct {
    shape: usize = 0,
    hz: f32 = 1,
    sync: usize = 0,
};
pub const Lane = struct {
    values: [16]f32 = @splat(0),
    probability: [16]f32 = @splat(1),
    length: usize = 16,
    sync: usize = 0,
    chance: f32 = 1,
};
pub const Config = struct {
    env: [4]Env = @splat(.{}),
    pairs: [4]Env = @splat(.{}),
    lfo: [5]Lfo = @splat(.{}),
    motion: [4]Lane = @splat(.{}),
};
pub const Values = struct {
    env: [4]f32 = @splat(0),
    pairs: [4]f32 = @splat(0),
    lfo: [5]f32 = @splat(0),
    motion: [4]f32 = @splat(0),
    steps: [4]u8 = @splat(255),
    active: bool = false,
};

fn unit(v: f32) f32 {
    return std.math.clamp(v, 0, 1);
}

// Address random choices by source and cycle. Muting one lane, changing the
// control interval or switching LFO shapes never reorders the other streams.
fn draw(seed: u32, source: usize, cycle: u32) f32 {
    var x = (seed ^ (@as(u32, @intCast(source + 1)) *% 0x9e3779b9)) +% cycle *% 0x632be5ab;
    x = (x ^ (x >> 16)) *% 0x7feb352d;
    x = (x ^ (x >> 15)) *% 0x846ca68b;
    x ^= x >> 16;
    return @as(f32, @floatFromInt(x >> 8)) * (1.0 / 16777216.0);
}

/// Normalized capacitor response between segment endpoints. The comparator
/// trips after up to 4.6 time constants, at 99% of a full-scale transition.
pub fn curveAt(progress: f32, curve: f32) f32 {
    const t = unit(progress);
    const k = 4.60517 * std.math.clamp(curve, -1, 1);
    if (@abs(k) < 0.001 or t == 0 or t == 1) return t;
    return (1 - @exp(-k * t)) / (1 - @exp(-k));
}

const Contour = struct {
    stage: enum { idle, delay, attack, hold, decay, sustain, release } = .idle,
    elapsed: f64 = 0,
    start: f32 = 0,
    value: f32 = 0,
    rc: f32 = 1,
    bend: f32 = 0,

    fn trigger(e: *Contour, offset: f32, variation: f32) void {
        e.* = .{ .stage = .delay, .rc = 1 + offset * (1 + 0.16 * variation), .bend = offset * variation * 0.25 };
    }

    fn run(e: *Contour, p: *const Env, held: bool, ms: f64) f32 {
        if (e.stage == .idle) return 0;
        if (!held and e.stage != .release) {
            e.stage = .release;
            e.elapsed = 0;
            e.start = e.value;
            if (e.start == 0) {
                e.stage = .idle;
                return 0;
            }
        }
        const floor = unit(p.sustain);
        const curve = p.curve + e.bend;
        e.elapsed += ms / e.rc;
        // Consume leftover time when crossing stages. Zero-length segments
        // pass straight through. A loop begins at the decay endpoint.
        while (true) {
            const duration: f64 = switch (e.stage) {
                .idle => return 0,
                .delay => @max(0, p.delay),
                .attack => @max(0, p.attack),
                .hold => @max(0, p.hold),
                .decay => @max(0, p.decay),
                .release => @max(0, p.release),
                .sustain => {
                    e.value = floor;
                    if (!p.loop) {
                        e.elapsed = 0;
                        return e.value;
                    }
                    const cycle = @as(f64, @max(0, p.delay)) + @max(0, p.attack) + @max(0, p.hold) + @max(0, p.decay);
                    if (cycle <= 1e-7) {
                        e.elapsed = 0;
                        return e.value;
                    }
                    if (e.elapsed >= cycle) e.elapsed = @mod(e.elapsed, cycle);
                    e.start = floor;
                    e.stage = .delay;
                    continue;
                },
            };
            const target: f32 = switch (e.stage) {
                .delay => e.start,
                .attack, .hold => 1,
                .decay => floor,
                .release => 0,
                else => unreachable,
            };
            if (e.elapsed + 1e-9 < duration) {
                const fraction = curveAt(@floatCast(e.elapsed / duration), curve);
                e.value = unit(e.start + (target - e.start) * fraction);
                return e.value;
            }
            e.elapsed = @max(0, e.elapsed - duration);
            e.value = target;
            e.start = target;
            e.stage = switch (e.stage) {
                .delay => .attack,
                .attack => .hold,
                .hold => .decay,
                .decay => .sustain,
                .release => .idle,
                else => unreachable,
            };
        }
    }
};

const Clock = struct {
    phase: f64 = 0,
    cycle: u32 = 0,

    fn advance(c: *Clock, turns: f64) bool {
        const next = c.phase + turns;
        const wraps = @floor(next + 1e-10);
        c.phase = @max(0, next - wraps);
        c.cycle +%= @intFromFloat(wraps);
        return wraps > 0;
    }

    fn sample(c: *Clock, cfg: Lfo, dt: f64, beats: f64, seed: u32, index: usize) f32 {
        const t: f32 = @floatCast(c.phase);
        const x: f32 = switch (cfg.shape) {
            0 => @sin(std.math.tau * t),
            1 => 4 * @abs(t - 0.5) - 1,
            2 => 2 * t - 1,
            3 => if (t < 0.5) 1 else -1,
            else => 2 * draw(seed, index, c.cycle) - 1,
        };
        const span = sync_beats[@min(cfg.sync, sync_beats.len - 1)];
        _ = c.advance(if (span > 0) beats / span else dt * @max(0, cfg.hz));
        return x;
    }
};

const Stepper = struct {
    clock: Clock = .{},
    previous: u8 = 255,
    pass: bool = false,

    fn advance(s: *Stepper, lane: *const Lane, beats: f64, seed: u32, index: usize, v: *Values) void {
        const span = sync_beats[@min(lane.sync, sync_beats.len - 1)];
        if (span == 0) {
            s.* = .{};
            return;
        }
        const i: u8 = @intCast(s.clock.cycle % std.math.clamp(lane.length, 1, lane.values.len));
        if (s.previous != i) {
            s.pass = draw(seed, 5 + index, s.clock.cycle) < unit(lane.chance) * unit(lane.probability[i]);
            s.previous = i;
        }
        v.steps[index] = i;
        if (s.pass) v.motion[index] = std.math.clamp(lane.values[i], -1, 1);
        if (s.clock.advance(beats / span)) s.previous = 255;
    }
};

seed: u32 = 0,
envelopes: [4]Contour = @splat(.{}),
pairs: [4]Contour = @splat(.{}),
lfos: [5]Clock = @splat(.{}),
lanes: [4]Stepper = @splat(.{}),

/// A card's RC offset is a signed ratio. Its eight capacitors keep their
/// relative offsets across notes, independent of the sample-and-hold seed.
pub fn trigger(s: *Self, seed: u32, tolerance: f32) void {
    s.* = .{ .seed = seed };
    const offset = std.math.clamp(tolerance, -0.2, 0.2);
    for (&s.envelopes, [_]f32{ 0.31, -0.86, -0.14, 0.73 }) |*e, variation| e.trigger(offset, variation);
    for (&s.pairs, [_]f32{ -0.65, 0.19, 0.92, -0.42 }) |*e, variation| e.trigger(offset, variation);
}

/// Oscillator and motion values are sampled at the leading edge. The
/// envelope targets are at the end of the span for per-sample interpolation.
pub fn tick(s: *Self, cfg: *const Config, held: bool, rate: f32, tempo: f32, frames: usize) Values {
    var v = Values{};
    const seconds = @as(f64, @floatFromInt(frames)) / @max(1, rate);
    const beats = seconds * @max(1, tempo) / 60;
    for (&s.envelopes, &cfg.env, &v.env) |*e, *p, *y| y.* = e.run(p, held, seconds * 1000);
    for (&s.pairs, &cfg.pairs, &v.pairs) |*e, *p, *y| y.* = e.run(p, held, seconds * 1000);
    v.active = s.envelopes[0].stage != .idle;
    for (&s.lfos, cfg.lfo, &v.lfo, 0..) |*l, p, *y, i| y.* = l.sample(p, seconds, beats, s.seed, i);
    for (&s.lanes, &cfg.motion, 0..) |*lane, *p, i| lane.advance(p, beats, s.seed, i, &v);
    return v;
}

test "Ion P8 four independent pair ADSRs retain card offsets and the main amp owns the gate" {
    const t = std.testing;
    var gen = Self{};
    var cfg = Config{};
    cfg.env[0].release = 4;
    for (&cfg.pairs, [_]f32{ 4, 8, 16, 32 }, [_]f32{ 0.25, 0.5, 0.75, 1 }) |*p, ms, level| {
        p.* = .{ .attack = ms, .decay = ms, .sustain = level, .release = ms / 2, .curve = 0 };
    }
    gen.trigger(17, 0);
    try t.expectEqual([4]f32{ 1, 0.5, 0.25, 0.125 }, gen.tick(&cfg, true, 48000, 120, 48 * 4).pairs);
    try t.expectEqual([4]f32{ 0.25, 1, 0.5, 0.25 }, gen.tick(&cfg, true, 48000, 120, 48 * 4).pairs);
    try t.expectEqual([4]f32{ 0.25, 0.5, 0.75, 1 }, gen.tick(&cfg, true, 48000, 120, 48 * 56).pairs);
    const tail = gen.tick(&cfg, false, 48000, 120, 48 * 2);
    try t.expect(tail.active);
    try t.expectEqual([4]f32{ 0, 0.25, 0.5625, 0.875 }, tail.pairs);
    const stopped = gen.tick(&cfg, false, 48000, 120, 48 * 2);
    try t.expect(!stopped.active and stopped.pairs[3] > 0);

    cfg.pairs = @splat(.{ .attack = 8 });
    gen.trigger(2, 0.12);
    const varied = gen.tick(&cfg, true, 48000, 120, 48 * 4);
    for (varied.pairs, 0..) |voltage, i| {
        for (varied.pairs[0..i]) |previous| try t.expect(voltage != previous);
    }
    gen.trigger(7, 0.12);
    try t.expectEqual(varied.pairs, gen.tick(&cfg, true, 48000, 120, 48 * 4).pairs);
}

test "Ion P8 RC contours use true delay, hold, decay and release from the gate-off level" {
    const t = std.testing;
    const e = Env{ .delay = 5, .attack = 10, .hold = 12, .decay = 20, .sustain = 0.2, .release = 10, .curve = 0 };
    var cfg = Config{ .env = @splat(e) };
    cfg.env[1].curve = 1;
    cfg.env[2].curve = -1;
    cfg.env[3].delay = 11;
    for ([_]usize{ 32, 48, 96 }) |ms| {
        const rate: f32 = @floatFromInt(ms * 1000);
        var gen = Self{};
        gen.trigger(99, 0);
        try t.expectEqual(0, gen.tick(&cfg, true, rate, 120, ms * 5).env[0]);
        const middle = gen.tick(&cfg, true, rate, 120, ms * 5);
        try t.expectEqual(0.5, middle.env[0]);
        try t.expect(middle.env[1] > 0.9 and middle.env[2] < 0.1);
        try t.expectEqual(0, middle.env[3]);
        try t.expectEqual(1, gen.tick(&cfg, true, rate, 120, ms * 15).env[0]);
        try t.expectApproxEqAbs(0.6, gen.tick(&cfg, true, rate, 120, ms * 12).env[0], 0.00001);
        try t.expectApproxEqAbs(0.3, gen.tick(&cfg, false, rate, 120, ms * 5).env[0], 0.00001);
        try t.expect(!gen.tick(&cfg, false, rate, 120, ms * 5).active);
        gen.trigger(99, 0);
        _ = gen.tick(&cfg, true, rate, 120, ms);
        try t.expect(!gen.tick(&cfg, false, rate, 120, ms).active);
    }
}

test "Ion P8 loop carries partial spans, follows RC offset, and releases even with zero sustain" {
    const t = std.testing;
    var cfg = Config{};
    cfg.env[0] = .{ .attack = 8, .decay = 8, .sustain = 0, .release = 12, .curve = 0, .loop = true };
    var a = Self{};
    var b = Self{};
    a.trigger(12, 0);
    b.trigger(12, 0.12);
    const peak = a.tick(&cfg, true, 48000, 120, 384);
    const slow = b.tick(&cfg, true, 48000, 120, 384);
    try t.expect(peak.env[0] == 1 and slow.env[0] < 0.98);
    b.trigger(9284, 0.12);
    try t.expectEqual(slow.env, b.tick(&cfg, true, 48000, 120, 384).env);
    try t.expectEqual(0.5, a.tick(&cfg, true, 48000, 120, 48 * 44).env[0]);
    try t.expectEqual(0.25, a.tick(&cfg, false, 48000, 120, 288).env[0]);
    try t.expect(!a.tick(&cfg, false, 48000, 120, 288).active);
    a.trigger(12, 0);
    cfg.env[0] = .{ .attack = 0, .decay = 0, .sustain = 0.35, .loop = true };
    try t.expectEqual(0.35, a.tick(&cfg, true, 48000, 120, 16).env[0]);
}

test "Ion P8 free and synced LFOs hold one seeded voltage for a complete cycle" {
    const t = std.testing;
    var cfg = Config{};
    cfg.lfo[0] = .{ .shape = 4, .hz = 4 };
    cfg.lfo[1] = .{ .shape = 4, .sync = 5 };
    cfg.lfo[2] = .{ .shape = 2, .sync = 6 };
    cfg.lfo[3] = .{ .shape = 3, .sync = 5 };
    var gen = Self{};
    gen.trigger(1234, 0);
    const first = gen.tick(&cfg, true, 44100, 120, 5513);
    const second = gen.tick(&cfg, true, 44100, 120, 5512);
    const third = gen.tick(&cfg, true, 44100, 120, 5512);
    for (0..2) |i| {
        try t.expectEqual(first.lfo[i], second.lfo[i]);
        try t.expect(first.lfo[i] != third.lfo[i]);
    }
    try t.expect(first.lfo[0] != first.lfo[1]);
    try t.expectEqual(0, third.lfo[2]);
    try t.expect(first.lfo[3] == 1 and second.lfo[3] == -1);
    gen.trigger(1234, 0);
    try t.expectEqual(first.lfo, gen.tick(&cfg, true, 44100, 120, 16).lfo);
}

test "Ion P8 four motion clocks sample probability once and stay independent of render splits" {
    const t = std.testing;
    var cfg = Config{};
    cfg.motion[0] = .{ .sync = 3, .length = 3, .values = @splat(0.8), .chance = 1 };
    cfg.motion[0].probability[1] = 0;
    cfg.motion[1] = .{ .sync = 2, .length = 7, .values = @splat(0.3) };
    cfg.motion[2] = .{ .sync = 1, .length = 1, .values = @splat(-1), .chance = 0.5 };
    var a = Self{};
    var b = Self{};
    a.trigger(31, 0);
    b.trigger(31, 0);
    var hits: usize = 0;
    for (0..48) |i| {
        const x = a.tick(&cfg, true, 48000, 120, 3000);
        try t.expectEqual(@as(u8, @intCast((i / 2) % 3)), x.steps[0]);
        try t.expectEqual(@as(u8, @intCast((i * 3 / 4) % 7)), x.steps[1]);
        try t.expectEqual(255, x.steps[3]);
        if (x.steps[0] == 1) try t.expectEqual(0, x.motion[0]) else try t.expectEqual(0.8, x.motion[0]);
        if (x.motion[2] != 0) hits += 1;
        for (0..3) |_| {
            const split = b.tick(&cfg, true, 48000, 120, 1000);
            try t.expectEqual(x.motion[2], split.motion[2]);
        }
    }
    try t.expect(hits > 0 and hits < 48);
}
