//! Stereo rack adapter for ECOFX 4. The routing, patch bank and performance
//! controls are shared with the CLAP host in ecofx.zig.
const std = @import("std");
const d = @import("../../dsp.zig");
const fx = @import("ecofx.zig");
const Self = @This();
const clamp = std.math.clamp;

pub const names = fx.names;
pub const info = d.Info{
    .name = "ECOFX 4",
    .what = "Four-block FX",
    .words = "80s multieffects multi fx vintage chorus delay plate hall phaser pitch rotary flange vocoder quad routing",
    .side = "Aux",
    .cv = "Motion",
    .mix = 100,
    .params = &.{
        d.choice("PATCH", &names, 0),
        d.knob("MOTION", 50),
        d.knob("FEEDBACK", 50),
        d.knob("BALANCE", 50),
        d.knob("A MIX", 50),
        d.knob("B MIX", 50),
        d.knob("C MIX", 50),
        d.knob("D MIX", 50),
        d.knob("TIME", 50),
        d.knob("RATE", 50),
        d.knob("DEPTH", 50),
        d.knob("DECAY", 50),
        d.knob("TONE", 50),
        d.knob("DRIVE", 50),
        d.knob("AUX", 50),
        d.knob("OUTPUT", 50),
    },
};

const Controls = [info.params.len]f64;
rack: *fx.Rack,
base: fx.Config,
active: usize = 0,
requested: usize = 0,
started: bool = false,
sided: bool = false,
tempo: f64 = 120,
target: Controls = @splat(0),
smooth: Controls = @splat(0),
alpha: f64,
fade: f64 = 1,
fade_step: f64,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Self {
    try fx.validate(rate, fx.presets[0]);
    const rack = try alloc.create(fx.Rack);
    rack.init(rate, fx.presets[0]);
    return .{
        .rack = rack,
        .base = fx.presets[0],
        .alpha = 1 - @exp(-1 / (0.015 * rack.fs)),
        .fade_step = 1 / (0.004 * rack.fs),
    };
}

pub fn deinit(s: *Self, alloc: std.mem.Allocator) void {
    alloc.destroy(s.rack);
}

fn select(s: *Self) void {
    s.active = s.requested;
    s.base = fx.presets[s.active];
    s.rack.init(s.rack.fs, s.base);
}

pub fn begin(s: *Self, p: d.Reader(info.params), clock: *const d.Clock) void {
    s.sided = clock.sided;
    s.tempo = if (std.math.isFinite(clock.tempo)) clamp(clock.tempo, 30, 300) else 120;
    s.requested = if (std.math.isFinite(p.v[0])) @intFromFloat(clamp(@round(p.v[0]), 0, @as(f32, names.len - 1))) else s.active;
    // The rack handles overall wet/dry. The following seven entries match
    // the CLAP macros, followed by native controls relative to the program.
    s.target[0] = 1;
    for (p.v[1..], 1..) |v, i| {
        const u: f64 = if (std.math.isFinite(v)) clamp(@as(f64, v) / 100, 0, 1) else 0.5;
        s.target[i] = switch (i) {
            8, 11, 12, 13 => @exp2(4 * (u - 0.5)),
            9 => @exp2(6 * (u - 0.5)),
            10 => u - 0.5,
            15 => 2 * u,
            else => u,
        };
    }
    if (!s.started) {
        if (s.requested != s.active) s.select();
        s.smooth = s.target;
        s.started = true;
    }
}

fn update(s: *Self, cv: f32) void {
    const m = &s.smooth;
    for (m, s.target) |*v, goal| v.* += s.alpha * (goal - v.*);
    s.rack.cfg.bpm = s.tempo;
    // Derive settings from the original program each time, never from a
    // previous modulation result. The decoder reads a separate base so its
    // controls can combine with time, depth, decay and tone automation.
    for (&fx.presets[s.active].patches, &s.base.patches, &s.rack.cfg.patches) |*stock, *p, *q| {
        if (stock.kind == .bypass and s.base.sources != 5) continue;
        p.time = clamp(stock.time * m[8], 0.0001, 3.6);
        p.pre = clamp(stock.pre * m[8], 0, 0.5);
        p.rate = clamp(stock.rate * m[9], 0, 40);
        p.depth = clamp(stock.depth + m[10], 0, 1);
        p.decay = clamp(stock.decay * m[11], 0.05, 250);
        p.tone = clamp(stock.tone * m[12], 10, 20000);
        p.drive = clamp(stock.drive * m[13], 0.1, 32);
        q.time = p.time;
        q.pre = p.pre;
        q.rate = p.rate;
        q.depth = p.depth;
        q.decay = p.decay;
        q.tone = p.tone;
        q.drive = p.drive;
    }
    var macro = m[0..8].*;
    if (std.math.isFinite(cv)) macro[1] = clamp(macro[1] + 0.5 * cv, 0, 1);
    s.rack.macros(&s.base, macro);
}

pub fn tick(s: *Self, input: d.Pair, side: d.Pair, cv: f32) d.Pair {
    // A single engine fades to the direct signal over 4 ms, swaps while
    // inaudible and fades back. Retargeting during either ramp is safe.
    if (s.requested != s.active) {
        s.fade = @max(0, s.fade - s.fade_step);
        if (s.fade == 0) s.select();
    } else {
        s.fade = @min(1, s.fade + s.fade_step);
    }
    s.update(cv);
    const x: d.Pair = @select(f32, @abs(input) <= d.both(std.math.floatMax(f32)), input, d.both(0));
    const aux = if (s.sided) side else x;
    const send = s.smooth[14];
    var v = [4]f64{ x[0], x[1], aux[0], aux[1] };
    if (s.base.sources == 5) {
        // With a side cable the main pair supplies the modulator and Aux
        // the carrier. Otherwise retain the supplied left/right convention.
        if (s.sided) {
            v[0] = 0.5 * (v[0] + v[1]);
            v[1] = 0.5 * (v[2] + v[3]);
        }
        v[1] *= 2 * send;
    }
    const y = s.rack.tick(v);
    const fold = s.base.sources >= 2 and s.base.sources <= 4;
    var out: d.Pair = undefined;
    inline for (0..2) |i| {
        const wet = if (fold) y[i] + send * (y[i + 2] - y[i]) else y[i];
        out[i] = @floatCast((1 - s.fade) * clamp(@as(f64, x[i]), -16, 16) + s.fade * wet * s.smooth[15]);
    }
    return out;
}

fn settings(program: usize) [info.params.len]f32 {
    var p: [info.params.len]f32 = undefined;
    for (info.params, &p) |param, *v| v.* = @floatFromInt(param.initial);
    p[0] = @floatFromInt(program);
    return p;
}

test "ECOFX 4 neutral native controls reproduce all fourteen programs and stereo folds" {
    const a = std.testing.allocator;
    var s = try init(a, 48000);
    defer s.deinit(a);
    const reference = try a.create(fx.Rack);
    defer a.destroy(reference);
    for (fx.presets, 0..) |config, id| {
        const p = settings(id);
        const clock = d.Clock{ .rate = 48000, .tempo = @floatCast(config.bpm) };
        s.started = false;
        s.begin(.{ .v = &p }, &clock);
        reference.init(clock.rate, config);
        for (0..4096) |n| {
            const x = d.Pair{ if (n % 79 == 0) 0.3 else 0, if (n % 41 == 0) -0.2 else 0 };
            const y = s.tick(x, d.both(0), 0);
            const raw = reference.tick(.{ x[0], x[1], x[0], x[1] });
            inline for (0..2) |i| {
                const expected = if (config.sources >= 2 and config.sources <= 4) 0.5 * (raw[i] + raw[i + 2]) else raw[i];
                try std.testing.expectApproxEqAbs(@as(f32, @floatCast(expected)), y[i], 0.000001);
            }
        }
    }
}

test "ECOFX 4 tempo, auxiliary return, external carrier and time CV" {
    var s = try init(std.testing.allocator, 48000);
    defer s.deinit(std.testing.allocator);
    const clock = d.Clock{ .rate = 48000, .tempo = 150, .sided = true };
    var p = settings(5);
    p[14] = 100;
    s.begin(.{ .v = &p }, &clock);
    try std.testing.expect(s.tick(d.both(0), d.both(0.1), 0)[0] != 0);
    try std.testing.expectEqual(@as(f64, 150), s.rack.cfg.bpm);
    p = settings(4);
    p[10] = 0; // disable sibilance
    s.started = false;
    s.begin(.{ .v = &p }, &clock);
    var energy: f64 = 0;
    for (0..2000) |n| {
        const x: f32 = if (n % 32 < 16) 0.2 else -0.2;
        const y = s.tick(d.both(x), d.both(if (n < 1000) 0 else x), 0);
        if (n < 1000) try std.testing.expectEqual(@as(f32, 0), y[0]);
        energy += y[0] * y[0];
    }
    try std.testing.expect(energy > 0.01);
    p = settings(0);
    s.started = false;
    s.begin(.{ .v = &p }, &clock);
    for (0..3) |_| _ = s.tick(d.both(0), d.both(0), 0.4);
    try std.testing.expectApproxEqAbs(@as(f64, 0.4), s.rack.mods[0], 0.000001);
}

test "ECOFX 4 retargets patch ramps and survives high-rate automation" {
    var s = try init(std.testing.allocator, 192000);
    defer s.deinit(std.testing.allocator);
    const clock = d.Clock{ .rate = 192000 };
    var p = settings(0);
    s.begin(.{ .v = &p }, &clock);
    const addr = s.rack;
    const x = d.Pair{ 0.2, -0.3 };
    _ = s.tick(x, d.both(0), 0);
    p[0] = 3;
    s.begin(.{ .v = &p }, &clock);
    for (0..384) |_| _ = s.tick(x, d.both(0), 0);
    try std.testing.expect(s.active == 0 and s.fade > 0 and s.fade < 1);
    p[0] = 13;
    s.begin(.{ .v = &p }, &clock);
    for (0..2048) |_| _ = s.tick(x, d.both(0), 0);
    try std.testing.expect(s.active == 13 and s.fade == 1);
    try std.testing.expectEqual(x, s.tick(x, d.both(0), 0));
    for (fx.presets, 0..) |_, id| {
        @memset(p[1..], if (id % 2 == 0) 100 else 0);
        p[0] = @floatFromInt(id);
        s.begin(.{ .v = &p }, &clock);
        for (0..2048) |_| {
            const y = s.tick(x, d.both(0), 1);
            try std.testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
        }
        try std.testing.expect(s.active == id and s.rack == addr);
        try fx.validate(clock.rate, s.rack.cfg);
    }
}
