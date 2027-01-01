//! King Fly. A mono voice per patched lane, with a stereo through bus.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const c = @import("../../../instruments/poly/circuits.zig");
const Self = @This();
const clamp = std.math.clamp;
pub const Kind = enum { kf_hornet, kf_house, kf_bee, kf_ant };
const Model = struct { name: []const u8, what: []const u8, tune: i32, shape: i32, hz: i32, q: i32, mode: i32, attack: i32, release: i32 };
const models = [_]Model{
    .{ .name = "Hornet", .what = "Twin divider", .tune = 0, .shape = 40, .hz = 860, .q = 58, .mode = 0, .attack = 4, .release = 180 },
    .{ .name = "House Fly", .what = "Stepped logic", .tune = 12, .shape = 25, .hz = 1600, .q = 43, .mode = 1, .attack = 13, .release = 96 },
    .{ .name = "Bee", .what = "Fold and morph", .tune = 0, .shape = 31, .hz = 1140, .q = 31, .mode = 3, .attack = 65, .release = 420 },
    .{ .name = "Ant", .what = "Sub and pulse", .tune = -12, .shape = 55, .hz = 440, .q = 25, .mode = 0, .attack = 2, .release = 125 },
};
pub fn describe(k: Kind) *const Module.Descriptor {
    const all = comptime blk: {
        var list: [4]Module.Descriptor = undefined;
        for (models, 0..) |a, i| list[i] = .{ .name = "King Fly " ++ a.name, .what = a.what, .words = "edp wasp gnat cmos monosynth kobol dco morph modular", .in = &.{ v.cv("Pitch"), v.cv("Gate"), v.cv("Shape"), v.cv("Mod"), v.cv("Touch"), v.audio("Bus"), v.audio("In"), v.cv("Velo") }, .out = &.{ v.audio("Out"), v.audio("DCO"), v.cv("Env") }, .params = &.{
            v.range("Tune", -36, 36, a.tune),                                                   v.range("Fine", -100, 100, if (i == 2) 6 else 0),
            v.choice("DCO", &.{ "Twin", "Logic", "Morph", "Sub", "Fold", "Ring", "Input" }, i), v.knob("Shape", a.shape),
            v.range("Glide", 0, 1500, if (i == 3) 72 else 12),                                  v.choice("Mode", &.{ "LP", "BP", "HP", "Notch" }, a.mode),
            v.curved("Cutoff", 25, 18000, a.hz),                                                v.knob("Reso", a.q),
            v.curved("Attack", 1, 3000, a.attack),                                              v.curved("Release", 2, 5000, a.release),
            v.choice("Loop", &.{ "Hold", "Cycle", "8th", "16th" }, if (i == 1) 2 else 0),       v.knob("Level", if (i == 1) 38 else 65),
        } };
        break :blk list;
    };
    return &all[@backingInt(k)];
}
lanes: [sig.voices]Lane = @splat(.{}),
pub fn create(a: std.mem.Allocator, k: Kind) !*Self {
    const x = try a.create(Self);
    x.* = .{};
    for (&x.lanes) |*l| l.b.phase = 0.17 + 0.13 * @as(f32, @floatFromInt(@backingInt(k)));
    return x;
}
pub fn destroy(x: *Self, a: std.mem.Allocator) void {
    a.destroy(x);
}
const Lane = struct {
    a: c.Osc = .{},
    b: c.Osc = .{},
    hz: f32 = 0,
    env: f32 = 0,
    down: bool = false,
    held: bool = false,
    beat: f64 = 0,
    band: f32 = 0,
    low: f32 = 0,
    dc: f32 = 0,
    fn osc(l: *Lane, kind: i32, shape: f32, sr: f32) f32 {
        const d = l.hz / sr;
        const width = if (kind == 2) clamp((shape - 0.75) * 4, 0, 1) else shape;
        if (kind == 2) l.b.phase = @mod(l.a.phase * 2, 1);
        const a = l.a.tick(d, 0.5 - 0.445 * width, false);
        const b = l.b.tick(d * switch (kind) {
            2 => @as(f32, 2),
            5 => 1 + shape * 4,
            else => 1.004,
        }, 0.5 - 0.44 * shape, false);
        return switch (kind) {
            0 => 0.55 * a.saw + 0.45 * b.pulse,
            1 => @round((a.saw + (a.pulse - a.saw) * shape) * 7) / 7,
            2 => blk: {
                const nodes = [_]f32{ a.tri, a.saw, b.saw * 0.5, a.pulse };
                if (shape >= 0.75) break :blk a.pulse;
                const j: usize = @intFromFloat(shape * 4);
                break :blk nodes[j] + (nodes[j + 1] - nodes[j]) * (shape * 4 - @as(f32, @floatFromInt(j)));
            },
            3 => 0.63 * a.sub + 0.37 * a.pulse,
            4 => @sin(a.tri * (1.57 + shape * 8)),
            5 => a.pulse * b.tri,
            else => 0,
        };
    }
    fn filter(l: *Lane, input: f32, fs: f32, hz: f32, q: f32, mode: i32) f32 {
        // Asymmetric biased inverter followed by a trapezoidal SVF. Two
        // implicit corrections solve diode loading in the band feedback path.
        const x = c.sat(1.6 * input + 0.17) - c.sat(0.17);
        const g = @tan(std.math.pi * clamp(hz, 15, 0.40 * fs) / fs);
        const k = 1.95 - 1.90 * q;
        const u = l.band + g * (x - l.low);
        const den = 1 + g * (g + k);
        var bp = u / den;
        for (0..2) |_| {
            const z = clamp(2 * bp, -3, 3);
            const diodes = bp - 0.5 * c.sat(z);
            bp -= (den * bp + g * diodes - u) / (den + g * z * z / (1 + z * z));
        }
        const lp = l.low + g * bp;
        l.band = clamp(2 * bp - l.band, -5, 5);
        l.low = clamp(2 * lp - l.low, -5, 5);
        const hp = x - lp - k * bp - (bp - 0.5 * c.sat(2 * bp));
        const out = c.sat(switch (mode) {
            1 => bp,
            2 => hp,
            3 => lp + hp,
            else => lp,
        });
        l.dc += (out - l.dc) * (1 - @exp(-63 / fs));
        return out - l.dc;
    }
};
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) {
        _ = m.follow(ctx.frames);
        if (in.rewired) for (&x.lanes) |*l| {
            l.* = .{ .b = .{ .phase = l.b.phase } };
        };
    }
    const p = m.smooth;
    const fs: f32 = @floatCast(m.rate);
    const style = m.nearest(2);
    const loop = m.nearest(10);
    const attack = 1 - @exp(-4600 / (fs * @exp2(p[8])));
    const release = 1 - @exp(-4600 / (fs * @exp2(p[9])));
    const glide = 1 - @exp(-3200 / (fs * @max(0.01, p[4])));
    for (x.lanes[0..in.voices], 0..) |*l, n| for (from..to) |i| {
        const gate = in.cvAt(1, n, i) > 0.4;
        if (!l.held and gate) {
            l.down = false;
            l.beat = 0;
        }
        l.held = gate;
        const active = gate and (loop < 2 or l.beat < 0.48);
        if (loop >= 2) {
            l.beat += ctx.tempo / 60 * @as(f64, if (loop == 2) 2 else 4) / fs;
            l.beat -= @floor(l.beat);
        }
        if (loop != 1 or l.env < 0.01) l.down = false;
        if (loop == 1 and l.env > 0.96) l.down = true;
        if (active and !l.down) l.env += (1 - l.env) * attack else l.env -= l.env * release;
        if (l.env < 0.000001) l.env = 0;
        const f = clamp(v.middle * @exp2(clamp(in.cvAt(0, n, i) + p[0] / 12 + p[1] / 1200, -10, 8)), 1, fs * 0.38);
        const target = if (style <= 1) 1000000 / @round(1000000 / f) else f;
        if (l.hz == 0) l.hz = target;
        l.hz += (target - l.hz) * glide;
        const mod = clamp(in.cvAt(3, n, i), -1, 1);
        const press = clamp(in.cvAt(4, n, i), 0, 1);
        const shape = clamp(p[3] * 0.01 + mod * 0.46 + in.cvAt(2, n, i), 0, 1);
        const raw = l.osc(style, shape, fs);
        const audio = Module.finite(in.get(6, n, i));
        const y = l.filter(raw + (audio[0] + audio[1]) * 0.5, fs, @exp2(p[6] + l.env * 1.45 + mod * 1.2 + press * 2), p[7] * 0.01, m.nearest(5));
        const velo = if (in.count[7] == 0) 1 else 0.4 + 0.6 * clamp(in.cvAt(7, n, i), 0, 1);
        const gain = l.env * velo * p[11] * 0.0038 * (1 + press * 0.24);
        m.out[0].audio.data[n][i] = Module.finite(in.get(5, n, i)) + sig.both(y * gain);
        m.out[1].audio.data[n][i] = sig.both(raw);
        m.out[2].cv.data[n][i] = l.env;
    };
}

test "King Fly Shape changes every internal source and the external input has no dry DCO" {
    for (0..6) |style| {
        var left = Lane{ .hz = 221 };
        var right = left;
        var change: f32 = 0;
        for (0..512) |_| {
            change += @abs(left.osc(@intCast(style), 0.1, 48000) - right.osc(@intCast(style), 0.93, 48000));
        }
        try std.testing.expect(change > 1);
        try std.testing.expectEqual(@as(f32, 0), left.osc(6, 0.5, 48000));
    }
}
test "King Fly inverter and damping remain bounded at maximum resonance" {
    for ([_]f32{ 24000, 44100, 96000 }) |sr| for (0..4) |mode| {
        var l: Lane = .{};
        var energy: f32 = 0;
        for (0..4096) |i| {
            const x = l.filter(if (i % 11 < 5) 4 else -4, sr, if (i % 51 < 30) 25 else 18000, 1, @intCast(mode));
            try std.testing.expect(@abs(x) <= 2.01);
            energy += x * x;
        }
        try std.testing.expect(energy > 0.001);
    };
}
