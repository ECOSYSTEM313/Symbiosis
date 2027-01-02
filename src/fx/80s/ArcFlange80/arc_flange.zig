//! Arc Flange 80. Two 1,024-stage charge lines, each with its own moving
//! clock. The compander and leakage model follow charge through the line.
const std = @import("std");
const d = @import("../../dsp.zig");
const bbd = @import("../../bucket.zig");
const time = @import("../time.zig");
const Self = @This();
const Pair = d.Pair;
const both = d.both;
const clamp = std.math.clamp;
const cells = 512;
const Mode = enum { mono, stereo, cross, chorus };
const Compander = enum { off, tracked, loose };
const Sweep = enum { triangle, sine, drift, envelope };
pub const modes = [_][]const u8{ "Mono", "Stereo", "Cross", "Chorus" };
pub const info = d.Info{
    .name = "Arc Flange 80",
    .what = "BBD flanger",
    .words = "80s flanger analog stereo chorus bucket brigade through zero resonant cross feedback comb compander clock",
    .cv = "Clock",
    .mix = 50,
    .params = &.{
        d.choice("MODE", &modes, 2),
        .{ .name = "CENTER MS", .min = 50, .max = 1500, .initial = 285, .digits = 2, .log = true },
        .{ .name = "RATE HZ", .min = 25, .max = 5000, .initial = 185, .digits = 3, .log = true },
        d.knob("DEPTH", 48),
        d.range("FEEDBACK", -95, 95, 58),
        d.choice("WAVE", &.{ "Triangle", "Sine", "Drift", "Envelope" }, 0),
        d.range("PHASE R", 0, 360, 180),
        d.toggle("INVERT L", false),
        d.toggle("INVERT R", false),
        d.curved("TONE HZ", 500, 14000, 9400),
        d.range("DRIVE DB", -12, 18, 1),
        d.range("BIAS", -100, 100, 0),
        d.knob("LOSS", 12),
        d.knob("LEAK", 8),
        d.choice("COMPAND", &.{ "Off", "Tracked", "Loose" }, 1),
        d.range("WIDTH", 0, 200, 100),
        .{ .name = "ZERO", .max = 1, .initial = 0, .labels = &.{ "Off", "On" }, .fixed = true },
    },
};

const Stamp = struct { frame: u32 = 0, restore: f32 = 1 };

const Channel = struct {
    chip: bbd.Chip(cells) = .{},
    history: [cells]Stamp = @splat(.{}),
    read: Stamp = .{},
    level: f32 = 0,
    expander: f32 = 0,
    period: f32 = 0,

    fn tick(ch: *Channel, s: *const Self, noise: *d.Noise, x: f32, requested: f32) f32 {
        if (ch.period == 0) ch.period = requested;
        ch.period += s.slew * (requested - ch.period);
        // 512 two-phase cycles per transit. Even at 8 kHz and the
        // shortest delay, the chip advances at most 129 cells per frame.
        const speed = (cells * 1000) / (s.rate * ch.period);
        const first = ch.chip.head;
        const mag = @abs(x);
        ch.level += (mag - ch.level) * (if (mag > ch.level) s.attack else s.release);
        const restore = if (s.comp == .off) 1 else clamp(@sqrt(0.1 + ch.level), 0.32, 1.5);
        var v = x / restore;
        // Moving the bias leaves less headroom on one half-cycle.
        v /= 1 + s.drive * @max(0, s.bias * v);
        const raw = ch.chip.tick(&s.filter, v, speed, s.drive, s.make, 0, noise);

        // Use the chip's actual clock crossings for the control history.
        // Every event in one host frame shares one control value. The
        // outgoing sample retains its original inverse gain through a sweep.
        const next = ch.chip.head;
        if (first != next) {
            ch.read = ch.history[(next -% 1) & (cells - 1)];
            var i = first;
            while (i != next) : (i = (i + 1) & (cells - 1)) {
                ch.history[i] = .{ .frame = s.frame, .restore = restore };
            }
        }
        const age: f32 = @floatFromInt(s.frame -% ch.read.frame);
        const retained = s.transfer * @exp(-age * s.leak);
        ch.expander += (@abs(raw) - ch.expander) * (if (@abs(raw) > ch.expander) s.loose_attack else s.loose_release);
        var recover = ch.read.restore;
        if (s.comp == .loose) {
            // A slower independent rectifier lets the gain lag the program.
            recover += 0.38 * (clamp(0.32 + ch.expander, 0.32, 1.25) - recover);
        }
        // Imperfect two-phase cancellation. Only allow the clock residual
        // into the passband when the host rate can represent it.
        var residual: f32 = 0;
        if (speed < 0.48 and s.bleed > 0) {
            const guard = @min(1, (0.48 - speed) * 20);
            const ratio = speed * s.rate / 14000;
            const square = ratio * ratio;
            residual = guard * s.bleed * @sin(std.math.tau * ch.chip.left) / (1 + square * square);
        }
        return raw * recover * retained + residual;
    }
};

rate: f32,
lines: [2]Channel = @splat(.{}),
filter: bbd.Filter,
noise: d.Noise = .{},
direct: d.Line,
lag: usize = 0,
dry_sample: Pair = both(0),
frame: u32 = 0,
lfo: d.Lfo = .{},
mode: Mode = .cross,
comp: Compander = .tracked,
wave: Sweep = .triangle,
center: time.Glide = .{},
depth: time.Glide = .{},
regen: time.Glide = .{},
width: time.Glide = .{},
phase_r: f32 = 0.5,
invert: Pair = both(1),
polarity: Pair = both(1),
attack: f32,
release: f32,
loose_attack: f32,
loose_release: f32,
slew: f32,
drive: f32 = 1,
make: f32 = 1,
bias: f32 = 0,
transfer: f32 = 1,
leak: f32 = 0,
bleed: f32 = 0,
last: Pair = both(0),
hp: d.Svf = .{},
high: d.Svf.Setup,
lp: d.Svf = .{},
low: d.Svf.Setup = .{},
envelope: f32 = 0,

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    if (!std.math.isFinite(rate) or rate < 8000 or rate > 384000) return error.BadSampleRate;
    return .{
        .rate = rate,
        .filter = .init(@min(14000, 0.36 * rate), rate),
        .direct = try .init(a, 0.004 * rate),
        .high = .init(.high, 75, 0.7071, 0, rate),
        .attack = d.reach(0.75, rate),
        .release = d.reach(65, rate),
        .loose_attack = d.reach(5, rate),
        .loose_release = d.reach(175, rate),
        .slew = d.reach(3, rate),
    };
}

pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.direct.deinit(a);
}

/// The dry reference waits 4 ms when through-zero flanging is enabled.
/// Only this fixed delay belongs to the host's compensation graph.
pub fn behind(p: d.Reader(info.params), rate: f32) u32 {
    if (!std.math.isFinite(rate) or rate <= 0 or rate > 384000 or !(p.get("ZERO") >= 0.5)) return 0;
    return @intFromFloat(@round(0.004 * rate));
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.dry_sample;
}

pub fn begin(s: *Self, panel: d.Reader(info.params), _: *const d.Clock) void {
    var values: [info.params.len]f32 = undefined;
    for (&values, panel.v, info.params) |*v, x, spec| {
        v.* = if (std.math.isFinite(x)) clamp(x, @as(f32, @floatFromInt(spec.min)), @as(f32, @floatFromInt(spec.max))) else @floatFromInt(spec.initial);
    }
    const p = d.Reader(info.params){ .v = &values };
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    s.comp = @fromBackingInt(@intCast(p.pick("COMPAND")));
    s.wave = @fromBackingInt(@intCast(p.pick("WAVE")));
    s.lag = behind(p, s.rate);
    const chorus = s.mode == .chorus;
    s.center.tune(@max(if (chorus) @as(f32, 5) else 0.5, p.get("CENTER MS")), s.rate);
    s.depth.tune(p.part("DEPTH") * (if (chorus) @as(f32, 0.79) else 2.45), s.rate);
    s.regen.tune(if (chorus) 0 else p.part("FEEDBACK"), s.rate);
    s.width.tune(p.part("WIDTH"), s.rate);
    s.lfo.step = p.get("RATE HZ") / s.rate;
    s.phase_r = p.get("PHASE R") / 360;
    s.invert = .{ if (p.on("INVERT L")) -1 else 1, if (p.on("INVERT R")) -1 else 1 };
    if (s.lines[0].period == 0) s.polarity = s.invert;
    s.drive = 0.35 * p.gain("DRIVE DB");
    s.make = 1 / s.drive;
    s.bias = p.part("BIAS");
    // Transfer loss applies per stage. Leakage instead depends on the
    // time a charge was stored, even when its clock changed mid-transit.
    s.transfer = @exp(1024 * @log(1 - 0.00042 * p.part("LOSS")));
    s.leak = 38 * p.part("LEAK") / s.rate;
    s.bleed = 0.004 * p.part("LEAK");
    s.low = .init(.low, @min(0.43 * s.rate, p.get("TONE HZ")), 0.7071, 0, s.rate);
}

fn motion(s: *const Self, phase: f32) f32 {
    return switch (s.wave) {
        .triangle => s.lfo.at(1, phase),
        .sine => s.lfo.at(0, phase),
        .drift => s.lfo.at(6, phase),
        .envelope => s.envelope / (0.15 + s.envelope) * @cos(std.math.tau * phase),
    };
}

fn mono(x: Pair) Pair {
    return both((x[0] + x[1]) * 0.5);
}

fn clean(x: f32) f32 {
    return if (std.math.isFinite(x)) clamp(x, -8, 8) else 0;
}

pub fn tick(s: *Self, in: Pair, _: Pair, cv: f32) Pair {
    const input = Pair{ clean(in[0]), clean(in[1]) };
    s.direct.push(input);
    s.dry_sample = s.direct.tap(s.lag);

    const level = d.loudest(input);
    s.envelope += (level - s.envelope) * (if (level > s.envelope) s.attack else s.release);
    const depth = s.depth.next();
    const center = s.center.next();
    const bend = clamp(clean(cv), -1, 1);
    const fb = s.regen.next();
    const bus = switch (s.mode) {
        .mono => mono(input + s.last * both(fb)),
        .stereo => input + s.last * both(fb),
        .cross => input + d.swap(s.last) * both(fb),
        .chorus => input,
    };

    var samples: Pair = undefined;
    inline for (0..2) |ch| {
        const wave = s.motion(if (ch == 0) 0 else s.phase_r);
        const ms = center * @exp2(depth * wave - bend);
        const target = clamp(ms, if (s.mode == .chorus) @as(f32, 5) else 0.5, 15);
        samples[ch] = s.lines[ch].tick(s, &s.noise, bus[ch], target);
    }
    s.lfo.next();
    s.frame +%= 1;
    const wet = s.hp.tick(&s.high, samples);
    // The output matrix is outside the return path. Flipping a wet
    // polarity changes the comb without changing its regeneration.
    s.last = d.limit(s.lp.tick(&s.low, wet), 2);
    s.polarity += both(s.slew) * (s.invert - s.polarity);
    const signed = wet * s.polarity;
    const width = s.width.next();
    return if (s.mode == .mono) mono(signed) else d.widen(signed, width);
}

const Probe = struct {
    values: [info.params.len]f32 = blk: {
        var vals: [info.params.len]f32 = undefined;
        for (info.params, 0..) |p, i| vals[i] = @floatFromInt(p.initial);
        break :blk vals;
    },

    fn set(p: *Probe, comptime name: []const u8, x: f32) void {
        inline for (info.params, 0..) |spec, i| {
            if (comptime std.mem.eql(u8, name, spec.name)) {
                p.values[i] = x;
                return;
            }
        }
        @compileError("unknown parameter " ++ name);
    }

    fn fixed() Probe {
        var p: Probe = .{};
        p.set("MODE", 1);
        p.set("CENTER MS", 300);
        p.set("DEPTH", 0);
        p.set("FEEDBACK", 0);
        p.set("DRIVE DB", -12);
        p.set("COMPAND", 0);
        p.set("LOSS", 0);
        p.set("LEAK", 0);
        return p;
    }

    fn apply(p: *const Probe, s: *Self) void {
        s.begin(.{ .v = &p.values }, &.{ .rate = s.rate });
    }
};

test "Arc Flange 80 wet impulse moves across a fixed compensated dry path" {
    const a = std.testing.allocator;
    var p = Probe.fixed();
    try std.testing.expectEqual(@as(u32, 0), behind(.{ .v = &p.values }, 48000));
    p.set("ZERO", 1);
    for ([_]f32{ 48000, 96000, 192000 }) |rate| {
        const frames = behind(.{ .v = &p.values }, rate);
        try std.testing.expectEqual(@as(u32, @intFromFloat(rate / 250)), frames);
        for ([_]f32{ 200, 600 }) |hundredths| {
            var s = try init(a, rate);
            defer s.deinit(a);
            p.set("CENTER MS", hundredths);
            p.apply(&s);
            var peak: f32 = 0;
            var arrival: usize = 0;
            for (0..2 * frames) |i| {
                const x = both(if (i == 0) 0.4 else 0);
                const y = s.tick(x, both(0), 0);
                try std.testing.expectEqual(both(if (i == frames) 0.4 else 0), s.dry(x));
                if (d.loudest(y) > peak) {
                    peak = d.loudest(y);
                    arrival = i;
                }
            }
            const position: f32 = @floatFromInt(arrival);
            try std.testing.expect(peak > 0.02);
            try std.testing.expectApproxEqAbs(rate * hundredths / 100000, position, 0.00015 * rate);
            try std.testing.expect((arrival < frames) == (hundredths < 400));
        }
    }
}

test "Arc Flange 80 mono, stereo, cross and chorus have distinct feedback paths" {
    const a = std.testing.allocator;
    var p = Probe.fixed();
    p.set("FEEDBACK", 85);
    for (0..4) |mode| {
        var s = try init(a, 48000);
        defer s.deinit(a);
        p.set("MODE", @floatFromInt(mode));
        p.apply(&s);
        var first: f32 = 0;
        var second = both(0);
        const t: usize = if (mode == 3) 240 else 144;
        for (0..3 * t) |n| {
            const y = s.tick(if (n == 0) .{ 0.6, 0 } else both(0), both(0), 0);
            if (mode == 0) try std.testing.expectEqual(y[0], y[1]);
            if (mode == 1 or mode == 3) try std.testing.expectEqual(@as(f32, 0), y[1]);
            if (n < t + 28) first = @max(first, d.loudest(y));
            if (n >= 2 * t and n < 2 * t + 32) second = @max(second, @abs(y));
        }
        try std.testing.expect(first > 0.05);
        switch (mode) {
            0, 1 => try std.testing.expect(second[0] > 0.025),
            2 => try std.testing.expect(second[1] > 0.025 and second[0] < 0.002),
            3 => try std.testing.expect(d.loudest(second) < 0.002),
            else => unreachable,
        }
    }
}

test "Arc Flange 80 complementary polarity nulls the wet mid without changing the return" {
    var p = Probe.fixed();
    p.set("INVERT R", 1);
    p.set("FEEDBACK", 65);
    p.set("COMPAND", 1);
    const a = std.testing.allocator;
    var s = try init(a, 48000);
    defer s.deinit(a);
    p.apply(&s);
    var energy: f32 = 0;
    for (0..6000) |n| {
        const y = s.tick(both(0.35 * @sin(0.16 * @as(f32, @floatFromInt(n)))), both(0), 0);
        try std.testing.expectEqual(@as(f32, 0), y[0] + y[1]);
        try std.testing.expectEqual(s.last[0], s.last[1]);
        energy += y[0] * y[0];
    }
    try std.testing.expect(energy > 5);
}

test "Arc Flange 80 clock CV preserves charge history as the clock accelerates" {
    var p = Probe.fixed();
    p.set("CENTER MS", 1500);
    p.set("COMPAND", 1);
    var s = try init(std.testing.allocator, 48000);
    defer s.deinit(std.testing.allocator);
    p.apply(&s);
    for (0..1500) |_| _ = s.tick(both(0.6), both(0), 0);
    const first = s.frame -% s.lines[0].read.frame;
    try std.testing.expect(first >= 719 and first <= 723);
    // The first charges to leave after the step spent most of their
    // transit in a slower clock. Their recovery still reflects the tone.
    for (0..100) |_| _ = s.tick(both(0), both(0), 1);
    const changing = s.frame -% s.lines[0].read.frame;
    try std.testing.expect(changing > 600 and changing < first);
    try std.testing.expect(s.lines[0].read.restore > 0.8);
    for (0..2500) |_| _ = s.tick(both(0), both(0), 1);
    const final = s.frame -% s.lines[0].read.frame;
    try std.testing.expect(final >= 359 and final <= 363);
}

test "Arc Flange 80 storage leakage follows transit time while per-stage loss stays fixed" {
    const a = std.testing.allocator;
    var p = Probe.fixed();
    p.set("LOSS", 87);
    p.set("LEAK", 100);
    for ([_]f32{ 100, 1200 }) |length| {
        p.set("CENTER MS", length);
        var s = try init(a, 48000);
        defer s.deinit(a);
        p.apply(&s);
        p.set("LEAK", 0);
        var clean_line = try init(a, 48000);
        defer clean_line.deinit(a);
        p.apply(&clean_line);
        p.set("LEAK", 100);
        var clean_energy: f64 = 0;
        var lossy_energy: f64 = 0;
        for (0..2000) |i| {
            const x = both(if (i == 0) 0.25 else 0);
            const y = s.tick(x, both(0), 0);
            const z = clean_line.tick(x, both(0), 0);
            clean_energy += z[0] * z[0];
            lossy_energy += y[0] * y[0];
        }
        try std.testing.expectApproxEqAbs(@as(f32, 0.688), s.transfer, 0.002);
        const expected = @exp(-38 * length * 0.00001);
        try std.testing.expectApproxEqAbs(@as(f64, expected), @sqrt(lossy_energy / clean_energy), 0.002);
    }
}

test "Arc Flange 80 bounded clock and stereo states at low and high host rates" {
    const a = std.testing.allocator;
    try std.testing.expectError(error.BadSampleRate, init(a, 0));
    for ([_]f32{ 8000, 44100, 192000, 384000 }) |rate| {
        var s = try init(a, rate);
        defer s.deinit(a);
        var p: Probe = .{};
        p.set("CENTER MS", 50);
        p.set("COMPAND", 2);
        p.set("FEEDBACK", -95);
        p.set("LOSS", 0);
        p.set("BIAS", 65);
        p.set("DRIVE DB", 18);
        p.set("LEAK", 100);
        p.set("WIDTH", 200);
        p.set("DEPTH", 100);
        p.set("RATE HZ", 5000);
        for (0..4) |waveform| {
            p.set("WAVE", @floatFromInt(waveform));
            p.apply(&s);
            for (0..256) |n| {
                const y = s.tick(.{ 1, -0.8 }, both(0), if (n < 128) 1 else -1);
                try std.testing.expect(d.loudest(y) < 4);
            }
        }
    }
}
