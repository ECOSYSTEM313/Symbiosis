//! Harmonize 80. Two independently clocked wet voices sharing a stereo
//! delay. The rack keeps the dry path at its original timing.
const std = @import("std");
const d = @import("../../dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Self = @This();
const clamp = std.math.clamp;
const tau = std.math.tau;
const Mode = enum { micro, parallel, reverse, cascade };
const Color = enum { clean, digital, analog };

pub const info = d.Info{
    .name = "Harmonize 80",
    .what = "Dual pitch shift",
    .words = "80s pitch shifter pitch micro pitch stereo detune doubler reverse grains cascade shimmer interval feedback delay",
    .mix = 32,
    .cv = "Shift",
    .params = &.{
        d.choice("MODE", &.{ "Micro", "Parallel", "Reverse", "Cascade" }, 0),
        d.range("SHIFT L", -24, 24, 7),
        d.range("SHIFT R", -24, 24, 12),
        d.range("FINE L", -100, 100, -8),
        d.range("FINE R", -100, 100, 8),
        d.range("DELAY L", 0, 750, 7),
        d.range("DELAY R", 0, 750, 12),
        d.range("WINDOW", 12, 160, 40),
        d.range("FEEDBACK", 0, 95, 12),
        d.knob("CROSS", 25),
        d.curved("TONE", 300, 20000, 11500),
        d.range("WIDTH", 0, 150, 100),
        .{ .name = "RATE", .min = 1, .max = 800, .initial = 23, .digits = 2, .log = true },
        d.knob("DEPTH", 2),
        d.choice("COLOR", &.{ "Clean", "Digital", "Analog" }, 1),
        d.knob("DRIVE", 20),
    },
};

// Six-pole Butterworth before storage. The two voices can transpose in
// opposite directions, so give each channel its own bandwidth.
const BandLimit = struct {
    const Section = struct {
        bp: Pair = both(0),
        lp: Pair = both(0),
        norm: Pair = both(1),
    };
    sections: [3]Section = @splat(.{}),
    g: Pair = both(0),
    amount: Pair = both(0),
    cached: Pair = both(0),

    fn tune(f: *BandLimit, ratio: Pair) void {
        const up = @max(both(1), ratio);
        if (@reduce(.And, f.cached == up)) return;
        f.cached = up;
        f.amount = @min(both(1), (up - both(1)) * both(10));
        f.g = @tan(both(std.math.pi * 0.36) / up);
        for (&f.sections, [_]f32{ 1.931852, 1.414214, 0.517638 }) |*s, k| {
            s.norm = both(1) / (both(1) + f.g * (f.g + both(k)));
        }
    }
    fn tick(f: *BandLimit, input: Pair) Pair {
        var x = input;
        for (&f.sections) |*s| {
            const bp = (s.bp + f.g * (x - s.lp)) * s.norm;
            x = s.lp + f.g * bp;
            s.bp = bp + bp - s.bp;
            s.lp = x + x - s.lp;
        }
        return input + (x - input) * f.amount;
    }
};

const Controls = struct {
    pitch: Pair = both(0), // octaves
    depth: f32 = 0,
    rate: f32 = 0,
    feedback: f32 = 0,
    cross: f32 = 0,
    tone: f32 = 0,
    width: f32 = 1,
    digital: f32 = 0,
    analog: f32 = 0,
    drive: f32 = 0,
    cascade: f32 = 0,
    reverse: f32 = 0,

    fn glide(c: *Controls, to: *const Controls, coeff: f32) void {
        inline for (@typeInfo(Controls).@"struct".field_names) |name| {
            const v = &@field(c, name);
            const amount = if (@TypeOf(v.*) == Pair) both(coeff) else coeff;
            v.* += (@field(to, name) - v.*) * amount;
        }
    }
};

const Timing = struct {
    delay: Pair = both(2), // frames back from the newest sample
    window: f32 = 1,
};
const Heads = struct {
    timing: Timing = .{},
    phase: [2]f64 = .{ 0, 0 },
};

line: d.Line,
rate: f32,
smoothing: f32,
ratio_glide: f32,
cut_dc: f32,
analog_pole: f32,
fade_step: f32,
ready: bool = false,
target: Controls = .{},
now: Controls = .{},
limit: BandLimit = .{},
heads: Heads = .{},
next: Heads = .{},
requested: Timing = .{},
fade: f32 = 1,
lfo: f64 = 0,
ret: Pair = both(0),
tone: Pair = both(0),
dc: Pair = both(0),
analog: Pair = both(0),
ratio: Pair = both(1),
shifted: Pair = both(0),
counter: u3 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Self {
    if (!std.math.isFinite(rate) or rate < 1000 or rate > 768000) return error.InvalidRate;
    return .{
        .line = try .init(alloc, 0.91 * rate + 8),
        .rate = rate,
        .smoothing = d.reach(8, rate),
        .ratio_glide = d.reach(1, rate),
        .cut_dc = d.corner(18, rate),
        .analog_pole = d.corner(10500, rate),
        .fade_step = 1 / (0.015 * rate),
    };
}
pub fn deinit(s: *Self, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}

pub fn begin(s: *Self, p: d.Reader(info.params), _: *const d.Clock) void {
    const mode: Mode = @fromBackingInt(@intCast(@min(3, p.pick("MODE"))));
    const color: Color = @fromBackingInt(@intCast(@min(2, p.pick("COLOR"))));
    const coarse: Pair = if (mode == .micro) both(0) else .{ p.get("SHIFT L"), p.get("SHIFT R") };
    const fine = Pair{ p.get("FINE L"), p.get("FINE R") };
    const delay = Pair{ p.get("DELAY L"), p.get("DELAY R") };
    const tone = p.get("TONE");
    s.requested = .{
        .delay = @max(both(2), delay * both(s.rate / 1000)),
        .window = clamp(p.get("WINDOW"), 12, 160) * s.rate / 1000,
    };
    s.target = .{
        .pitch = (coarse + fine * both(0.01)) / both(12),
        .feedback = clamp(p.part("FEEDBACK"), 0, 0.95),
        .cross = p.part("CROSS"),
        .tone = if (d.open(tone)) 1 else d.corner(tone, s.rate),
        .width = p.part("WIDTH"),
        .rate = p.get("RATE") / s.rate,
        .depth = p.get("DEPTH") / 1200,
        .digital = if (color == .digital) 1 else 0,
        .analog = if (color == .analog) 1 else 0,
        .drive = p.part("DRIVE"),
        .cascade = if (mode == .cascade) 1 else 0,
        .reverse = if (mode == .reverse) 1 else 0,
    };
    if (!s.ready) {
        s.now = s.target;
        s.heads.timing = s.requested;
    }
}

// Filter coefficients and modulation are refreshed at a fixed control
// rate, independent of host block boundaries. Phase itself stays continuous.
fn update(s: *Self, cv: f32) void {
    // Retiming by slewing a delay line can scan through hundreds of
    // samples per frame. Fade between independently advancing readers
    // instead. While fading, keep only the newest request for the next pair.
    if (s.fade == 1 and !std.meta.eql(s.requested, s.heads.timing)) {
        s.next = .{ .timing = s.requested, .phase = s.heads.phase };
        s.fade = 0;
    }
    const pitch_cv = if (std.math.isFinite(cv)) clamp(cv, -2, 2) else 0;
    const lfo: f32 = @floatCast(@sin(tau * s.lfo));
    const center = s.now.pitch + both(pitch_cv);
    const pitch = center + Pair{ lfo, -lfo } * both(s.now.depth);
    const ratio = @exp2(@min(both(2), @max(both(-2), pitch)));
    const smooth = if (s.ready) s.ratio_glide else 1;
    s.ratio += (ratio - s.ratio) * both(smooth);
    s.limit.tune(s.ratio);
    // A stationary pair of heads would make a comb filter. Crossfade to
    // a single tap for unison. Include peak modulation so a slow vibrato
    // does not toggle this path on each zero crossing.
    const moving = @min(both(1), (@abs(center) + both(s.now.depth)) * both(1200));
    const target = @max(moving, both(s.now.reverse));
    s.shifted += (target - s.shifted) * both(smooth);
    s.ready = true;
}

fn write(s: *Self, input: Pair) Pair {
    const c = &s.now;
    // Convex crossfeed keeps the return gain bounded. Width acts on the
    // monitor output only. In Cascade feed L into R one sample later and
    // let CROSS select which shifted voice returns to the first stage.
    const cross = s.ret + (d.swap(s.ret) - s.ret) * both(c.cross);
    const feedback = both(c.feedback) * cross / @sqrt(both(1) + cross * cross * both(0.25));
    const parallel = input + feedback;
    const cascade = Pair{ (input[0] + input[1]) * 0.5 + feedback[0], s.ret[0] };
    const x = parallel + (cascade - parallel) * both(c.cascade);
    // Unity small-signal slope in the loop. Truncation toward zero also
    // keeps fixed-point repeats from persisting at one least-significant bit.
    const drive = 1 + 3 * c.drive;
    const digital = @trunc(d.limit(x * both(drive), 1) * both(32767)) / both(32767 * drive);
    s.analog += (x - s.analog) * both(s.analog_pole);
    const warm = s.analog * both(0.8) + x * both(0.2);
    const analog = warm / @sqrt(both(1) + warm * warm * both(drive * drive));
    const clean = x / @sqrt(both(1) + x * x * both(c.drive * c.drive));
    return clean + (digital - clean) * both(c.digital) + (analog - clean) * both(c.analog);
}

fn voice(s: *const Self, h: *Heads, comptime ch: usize) f32 {
    const offset = h.timing.delay[ch];
    const window = h.timing.window;
    if (s.shifted[ch] < 0.00001) return s.line.smooth(offset)[ch];
    const a = h.phase[ch];
    const b = if (a < 0.5) a + 0.5 else a - 0.5;
    const left = s.line.smooth(offset + window * @as(f32, @floatCast(a)))[ch];
    const right = s.line.smooth(offset + window * @as(f32, @floatCast(b)))[ch];
    // Complementary Hann windows. At either wrap that head has zero gain.
    const hann: f32 = @floatCast(0.5 - 0.5 * @cos(tau * a));
    const y = right + (left - right) * hann;
    // Read velocity is 1 - d(delay)/dn. Reverse travels at -ratio.
    h.phase[ch] += (1 - @as(f64, s.ratio[ch]) * (1 - 2 * @as(f64, s.now.reverse))) / window;
    h.phase[ch] -= @floor(h.phase[ch]);
    if (s.shifted[ch] > 0.99999) return y;
    const straight = s.line.smooth(offset)[ch];
    return straight + (y - straight) * s.shifted[ch];
}

pub fn tick(s: *Self, in: Pair, _: Pair, cv: f32) Pair {
    if (s.counter == 0) s.update(cv);
    s.counter +%= 1;
    s.now.glide(&s.target, s.smoothing);
    s.lfo += s.now.rate;
    s.lfo -= @floor(s.lfo);
    const input: Pair = if (d.loudest(in) <= 8 and @reduce(.And, in == in)) in else .{
        if (std.math.isFinite(in[0])) clamp(in[0], -8, 8) else 0,
        if (std.math.isFinite(in[1])) clamp(in[1], -8, 8) else 0,
    };
    s.line.push(s.limit.tick(s.write(input)));
    var wet = Pair{ s.voice(&s.heads, 0), s.voice(&s.heads, 1) };
    if (s.fade < 1) {
        const alt = Pair{ s.voice(&s.next, 0), s.voice(&s.next, 1) };
        const t = s.fade;
        wet += (alt - wet) * both(t * t * (3 - 2 * t));
        s.fade = @min(1, t + s.fade_step);
        if (s.fade == 1) s.heads = s.next;
    }
    s.tone += (wet - s.tone) * both(s.now.tone);
    s.dc += (s.tone - s.dc) * both(s.cut_dc);
    s.ret = s.tone - s.dc;
    return d.widen(s.tone, s.now.width);
}

const testing = std.testing;
const TestPanel = struct {
    v: [info.params.len]f32 = undefined,
    fn clean() TestPanel {
        var p = TestPanel{};
        for (info.params, &p.v) |param, *x| x.* = @floatFromInt(param.initial);
        p.v[3] = 0;
        p.v[4] = 0;
        p.v[8] = 0;
        p.v[10] = 20000;
        p.v[13] = 0;
        p.v[14] = 0;
        p.v[15] = 0;
        return p;
    }
    fn apply(p: *const TestPanel, s: *Self) void {
        s.begin(.{ .v = &p.v }, &.{ .rate = s.rate, .frames = 64 });
    }
};

test "Harmonize 80 unison uses a single tap per side and ignores coarse pitch in Micro" {
    var s = try init(testing.allocator, 48000);
    defer s.deinit(testing.allocator);
    const p = TestPanel.clean();
    p.apply(&s);
    for (0..4800) |i| {
        const y = s.tick(if (i == 0) .{ 0.5, -0.75 } else both(0), both(0), 0);
        try testing.expectApproxEqAbs(@as(f32, if (i == 336) 0.5 else 0), y[0], 0.000001);
        try testing.expectApproxEqAbs(@as(f32, if (i == 576) -0.75 else 0), y[1], 0.000001);
    }
}

fn toneLevel(p: TestPanel, rate: f32, hz: f64, cv: f32, expected: [2]f64) !Pair {
    var s = try init(testing.allocator, rate);
    defer s.deinit(testing.allocator);
    p.apply(&s);
    var re: [2]f64 = @splat(0);
    var im: [2]f64 = @splat(0);
    const count: usize = @intFromFloat(rate / 4);
    for (0..count * 2) |i| {
        const t = tau * @as(f64, @floatFromInt(i)) / rate;
        const x: f32 = @floatCast(@sin(t * hz));
        const wet = s.tick(both(x), both(0), cv);
        if (i < count) continue;
        inline for (0..2) |ch| {
            re[ch] += wet[ch] * @cos(t * expected[ch]);
            im[ch] += wet[ch] * @sin(t * expected[ch]);
        }
    }
    var result: Pair = undefined;
    inline for (0..2) |ch| {
        result[ch] = @floatCast(2 * @sqrt(re[ch] * re[ch] + im[ch] * im[ch]) / @as(f64, @floatFromInt(count)));
    }
    return result;
}

test "Harmonize 80 micro detune has independent cents and CV adds octaves" {
    var p = TestPanel.clean();
    p.v[3] = -8;
    p.v[4] = 8;
    const expected = [2]f64{ 1000 * @exp2(-8.0 / 1200.0), 1000 * @exp2(8.0 / 1200.0) };
    const levels = try toneLevel(p, 48000, 1000, 0, expected);
    const opposite = try toneLevel(p, 48000, 1000, 0, .{ expected[1], expected[0] });
    try testing.expect(@reduce(.Min, levels) > 0.95);
    try testing.expect(@reduce(.Max, opposite) < 0.2);
    p.v[3] = 0;
    p.v[4] = 0;
    try testing.expect(@reduce(.Min, try toneLevel(p, 48000, 400, 1, .{ 800, 800 })) > 0.98);
    try testing.expect(@reduce(.Min, try toneLevel(p, 48000, 400, -1, .{ 200, 200 })) > 0.98);
}

test "Harmonize 80 parallel shifts split and cascade intervals accumulate" {
    var p = TestPanel.clean();
    p.v[0] = 1;
    p.v[1] = 12;
    p.v[2] = -12;
    for ([_]f32{ 44100, 96000 }) |rate| {
        const parallel = try toneLevel(p, rate, 400, 0, .{ 800, 200 });
        try testing.expect(@reduce(.Min, parallel) > 0.98);
    }
    p.v[0] = 3;
    p.v[2] = 12;
    const cascade = try toneLevel(p, 48000, 400, 0, .{ 800, 1600 });
    try testing.expect(@reduce(.Min, cascade) > 0.96);
}

test "Harmonize 80 reverse reads a ramp backward at the middle of a grain" {
    var s = try init(testing.allocator, 48000);
    defer s.deinit(testing.allocator);
    var p = TestPanel.clean();
    p.v[0] = 2;
    p.v[1] = 0;
    p.v[2] = 0;
    p.v[5] = 0;
    p.v[6] = 0;
    p.apply(&s);
    var previous: f32 = 0;
    for (0..1928) |i| {
        const x = (@as(f32, @floatFromInt(i)) - 960) * 0.0005;
        const y = s.tick(.{ x, 0 }, both(0), 0);
        try testing.expectEqual(0, y[1]);
        if (i == 1920) try testing.expectApproxEqAbs(-0.001, y[0], 0.000001);
        if (i >= 1914) try testing.expect(y[0] < previous);
        previous = y[0];
    }
}

test "Harmonize 80 feedback returns to the other voice and decays" {
    var s = try init(testing.allocator, 48000);
    defer s.deinit(testing.allocator);
    var p = TestPanel.clean();
    p.v[5] = 5;
    p.v[6] = 5;
    p.v[8] = 65;
    p.v[9] = 100;
    p.apply(&s);
    for (0..16000) |i| {
        const y = s.tick(if (i == 0) .{ 0.5, 0 } else both(0), both(0), 0);
        if (i < 481) try testing.expectEqual(0, y[1]);
        if (i == 481) try testing.expect(y[1] > 0.30 and y[1] < 0.325);
        if (i > 15000) try testing.expect(d.loudest(y) < 0.00001);
    }
}

test "Harmonize 80 upward playback rejects a strong out of band image" {
    var p = TestPanel.clean();
    p.v[0] = 1;
    p.v[1] = 12;
    p.v[2] = 0;
    // The left channel would reflect 36 kHz down to 12 kHz without a
    // bandwidth limit. The unshifted right must keep its own treble.
    const levels = try toneLevel(p, 48000, 18000, 0, .{ 12000, 18000 });
    try testing.expect(levels[0] < 0.01 and levels[1] > 0.98);
}

test "Harmonize 80 automation at full feedback keeps existing memory finite" {
    try testing.expectError(error.InvalidRate, init(testing.allocator, 0));
    for ([_]f32{ 22050, 48000, 192000 }) |rate| {
        var s = try init(testing.allocator, rate);
        defer s.deinit(testing.allocator);
        const memory = s.line.data.ptr;
        var p = TestPanel.clean();
        var energy: f32 = 0;
        for (0..100) |n| {
            for (info.params, &p.v, 0..) |param, *x, i| x.* = @floatFromInt(if ((i + n) % 3 == 0) param.min else param.max);
            p.v[0] = @floatFromInt(n % 4);
            p.v[5] = 0;
            p.v[8] = 95;
            p.v[14] = @floatFromInt(n % 3);
            p.apply(&s);
            try testing.expectEqual(memory, s.line.data.ptr);
            for (0..256) |i| {
                const x: f32 = if (i == 1) std.math.nan(f32) else @sin(@as(f32, @floatFromInt(i)) * 0.1);
                const wet = s.tick(.{ x, -0.5 }, both(0), x);
                try testing.expect(d.loudest(wet) < 12 and @reduce(.And, wet == wet));
                energy += @reduce(.Add, wet * wet);
            }
        }
        try testing.expect(energy > 0.01);
    }
}

test "Harmonize 80 retiming crossfades existing taps and lands on the newest request" {
    var s = try init(testing.allocator, 48000);
    defer s.deinit(testing.allocator);
    var p = TestPanel.clean();
    p.apply(&s);
    // The 500 Hz test tone has a 2 ms period. The initial, intermediate
    // and final delays are in phase, but a scan through the line would not be.
    for (0..42000) |i| {
        if (i == 39000 or i == 39300) {
            p.v[5] = if (i == 39000) 147 else 747;
            p.v[7] = if (i == 39000) 90 else 160;
            p.apply(&s);
        }
        const phase = tau * @as(f64, @floatFromInt(i % 96)) / 96;
        const x: f32 = @floatCast(@sin(phase));
        const y = s.tick(.{ x, 0 }, both(0), 0);
        if (i >= 39000) try testing.expectApproxEqAbs(-x, y[0], 0.00001);
    }
    try testing.expectEqual(747 * 48, s.heads.timing.delay[0]);
    try testing.expectEqual(160 * 48, s.heads.timing.window);
}

test "Harmonize 80 digital and analog colors change the wet path and return to silence" {
    var peak: [3]f32 = @splat(0);
    for (&peak, 0..) |*value, color| {
        var s = try init(testing.allocator, 48000);
        defer s.deinit(testing.allocator);
        var p = TestPanel.clean();
        p.v[14] = @floatFromInt(color);
        p.v[15] = 100;
        p.apply(&s);
        for (0..1024) |i| {
            const y = s.tick(if (i == 0) .{ 0.91, 0 } else both(0), both(0), 0);
            value.* = @max(value.*, y[0]);
            try testing.expectEqual(0, y[1]);
            if (i > 900) try testing.expect(@abs(y[0]) < 1e-8);
        }
    }
    try testing.expect(peak[0] > 0.6);
    try testing.expectApproxEqAbs(0.25, peak[1], 0.00001);
    try testing.expect(peak[2] > 0.1 and peak[2] < 0.248);
}
