//! A finite, feed-forward reflection field. Each incoming sample excites the
//! entire kernel, even if the previous strike is still ringing.
const std = @import("std");
const d = @import("../../dsp.zig");
const time = @import("../time.zig");
const Words = @import("words.zig");
const Pair = d.Pair;
const Self = @This();
const clamp = std.math.clamp;

pub const info = d.Info{ .name = "Cut Bloom 80", .what = "Gated ambience", .words = "80s nonlinear reverse gated reverb drums reflections bloom room envelope finite plate diffusion image", .mix = 35, .cv = "Shape", .params = &.{
    d.choice("SHAPE", &.{ "Gate", "Reverse", "Bloom", "Decay", "Ambience", "Reverse 2" }, 0),
    d.curved("LENGTH MS", 60, 1200, 385),
    d.range("PRE MS", 0, 140, 12),
    d.knob("DENSITY", 85),
    d.knob("CONTOUR", 68),
    d.curved("TONE", 600, 18000, 9200),
    d.range("WIDTH", 0, 180, 108),
    d.knob("DRIVE", 18),
    d.range("ATTACK MS", 0, 80, 4),
    d.knob("PLATEAU", 90),
    d.range("RELEASE MS", 0, 300, 32),
    d.knob("DIFFUSION", 74),
    d.knob("IMAGE", 78),
    d.range("SKEW", -100, 100, 30),
    d.choice("SYNC", &.{ "Free", "1/16", "1/8T", "1/8", "1/8D", "1/4", "1/2" }, 0),
    d.choice("WORD", &.{ "Float", "Range 12", "Fixed 28" }, 0),
} };
const count = 32;
const Reflection = struct { at: Pair, gain: Pair };
const scatter_ms = [_]f32{ 0.29, 0.71, 1.31, 2.63, 4.87 };
const divisions = [_]f32{ 0, 0.25, 1.0 / 3.0, 0.5, 0.75, 1, 2 };
const Parameters = d.Reader(info.params);
line: d.Line,
words: Words = .{},
rate: f32,
pre: time.Glide = .{},
span: time.Glide = .{},
low: time.Low = .{},
coeff: f32 = 0,
width: f32 = 1,
drive: f32 = 1,
taps: [count]Reflection = undefined,
scat: [scatter_ms.len]usize,
tail: f32,
scatter: f32 = 0,
normalize: f32 = 1,
history: [scatter_ms.len][2048]Pair = @splat(@splat(@splat(0))),
head: usize = 0,
last: ?Kernel = null,

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    var stages: [scatter_ms.len]usize = undefined;
    var tail: usize = 0;
    for (&stages, scatter_ms) |*stage, ms| {
        stage.* = clamp(@as(usize, @intFromFloat(@round(rate * 0.001 * ms))), 1, 2047);
        tail += stage.*;
    }
    return .{ .line = try d.Line.init(a, rate * 1.35), .rate = rate, .scat = stages, .tail = @floatFromInt(tail) };
}
pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.line.deinit(a);
}

fn duration(p: Parameters, tempo: f32) f32 {
    const division = divisions[p.pick("SYNC")];
    if (division == 0) return p.get("LENGTH MS");
    const bpm = if (std.math.isFinite(tempo)) clamp(tempo, 30, 300) else 120;
    return clamp(60000 * division / bpm, 60, 1200);
}

const Kernel = struct {
    shape: usize,
    density: f32,
    depth: f32,
    attack: f32,
    plateau: f32,
    release: f32,
    image: f32,
    skew: f32,

    // Normalized time within a single response. Freeze the shape at the
    // release boundary so the raised-cosine window starts without a jump.
    fn envelope(k: Kernel, u: f32, side: f32) f32 {
        const hold = 1 - k.release;
        const t = @min(u, hold);
        const rise = if (k.attack > 0) 1 - @exp(-4.6 * t / k.attack) else 1;
        const release = if (u > hold) 0.5 + 0.5 * @cos(std.math.pi * (u - hold) / k.release) else 1;
        const v = t / hold;
        const bend = side * k.skew * k.image;
        const body = switch (k.shape) {
            0 => @exp(-3 * (1 - k.plateau) * v),
            1 => v * v * (1 + 0.85 * bend * (1 - v)),
            2 => 4 * v * (1 - v),
            3 => (1 - v) * (1 - v),
            4 => 0.18 + 0.82 * @exp(-3.4 * v),
            else => v * v * v * v * (1 - bend * (1 - v)),
        };
        return 1 - k.depth + k.depth * body * rise * release;
    }

    fn design(k: Kernel, taps: *[count]Reflection) void {
        var power = d.both(0);
        const reverse = k.shape == 1 or k.shape == 5;
        for (taps, 0..) |*tap, i| {
            const n: f32 = @floatFromInt(i);
            // Stratified times retain the whole response at low density.
            const l = (n + time.wrap(n * 0.618 + 0.2)) / count;
            const r = (n + time.wrap(n * 0.414 + 0.7)) / count;
            const rank: f32 = @floatFromInt((i * 13) % count);
            const sign: f32 = if (@popCount(i & 13) % 2 == 0) 1 else -1;
            const alt: f32 = if (@popCount(i & 19) % 2 == 0) 1 else -1;
            inline for (0..2) |c| {
                const side: f32 = if (c == 0) 1 else -1;
                const offset = if (c == 0) l else l + k.image * (r - l);
                const sparse = (k.shape == 1 and c == 1) or (k.shape == 5 and c == 0);
                const active = (if (k.shape == 4) 20 + 12 * k.density else 8 + 24 * k.density) *
                    (if (sparse) 1 - 0.62 * k.image else 1);
                // Reverse 2 crowds the late end. The offset stays monotonic.
                const u = if (k.shape == 5) offset * (1.7 - 0.7 * offset) else offset;
                const phase = if (c == 0) sign else sign + k.image * (alt - sign);
                const pan = k.image * @as(f32, if (reverse) 0.23 else 0.48) *
                    @sin(std.math.tau * (u + 0.25 * k.skew));
                const gain = phase * @sqrt(1 + side * pan) * k.envelope(u, side) * clamp(active - rank, 0, 1);
                tap.at[c] = u;
                tap.gain[c] = gain;
                power[c] += gain * gain;
            }
        }
        const scale = d.both(0.68) / @sqrt(@max(power, d.both(1e-8)));
        for (taps) |*tap| tap.gain *= scale;
    }
};

pub fn begin(s: *Self, p: Parameters, clock: *const d.Clock) void {
    s.words.mode = @fromBackingInt(@intCast(p.pick("WORD")));
    const length = duration(p, clock.tempo);
    // Reserve the full scatter path before the end of the response.
    const frames = @max(1, s.rate * length * 0.001 - s.tail);
    s.span.tune(frames, s.rate);
    s.pre.tune(s.rate * p.get("PRE MS") * 0.001, s.rate);
    s.coeff = time.pole(p.get("TONE"), s.rate);
    s.width = p.part("WIDTH");
    s.drive = 0.25 + 2.5 * p.part("DRIVE");
    s.scatter = 0.84 * p.part("DIFFUSION");
    s.normalize = 1 / @sqrt(1 + s.scatter * s.scatter);
    const release = @min(0.7, p.get("RELEASE MS") / length);
    const kernel = Kernel{
        .shape = p.pick("SHAPE"),
        .density = p.part("DENSITY"),
        .depth = p.part("CONTOUR"),
        .attack = @min(1 - release, p.get("ATTACK MS") / length),
        .plateau = p.part("PLATEAU"),
        .release = release,
        .image = p.part("IMAGE"),
        .skew = p.part("SKEW"),
    };
    if (s.last == null or !std.meta.eql(s.last.?, kernel)) {
        kernel.design(&s.taps);
        s.last = kernel;
    }
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    var v = d.tanh(x * d.both(s.drive)) * d.both(1 / s.drive);
    v = s.words.acquire(v);
    // Five feed-forward stages create up to 32 arrivals per tap. Unlike
    // recursive allpasses, the longest path has a known finite duration.
    for (&s.history, s.scat, 0..) |*h, delay, k| {
        const tap = h[(s.head -% delay) & 2047];
        h[s.head] = v;
        v = (v + d.swap(tap) * d.both(if (k % 2 == 1) -s.scatter else s.scatter)) * d.both(s.normalize);
    }
    s.head = (s.head + 1) & 2047;
    s.line.push(s.words.store(v));
    const span = s.span.next();
    const start = s.pre.next();
    var out = d.both(0);
    var mac = Words.Mac{};
    for (&s.taps) |*t| {
        const pos = d.both(start) + d.both(span) * t.at;
        const shade = 1 + clamp(cv, -1, 1) * (2 * t.at[0] - 1);
        const source = time.stereoTap(&s.line, pos[0], pos[1]);
        s.words.mix(&mac, &out, source, t.gain * d.both(shade));
    }
    return d.widen(s.low.run(out, s.coeff), s.width);
}

fn defaults() [info.params.len]f32 {
    var v: [info.params.len]f32 = undefined;
    for (&v, info.params) |*x, p| x.* = @floatFromInt(p.initial);
    return v;
}

test "Cut Bloom 80 six impulse fields stay finite, causal and correctly weighted" {
    var v = defaults();
    v[1] = 300;
    v[2] = 20;
    v[4] = 100;
    for (0..6) |shape| {
        var s = try init(std.testing.allocator, 48000);
        defer s.deinit(std.testing.allocator);
        v[0] = @floatFromInt(shape);
        s.begin(.{ .v = &v }, &.{ .rate = 48000 });
        var early: f32 = 0;
        var late: f32 = 0;
        for (0..18000) |i| {
            const y = s.tick(d.both(if (i == 0) 0.5 else 0), d.both(0), 0);
            if (i < 960 or i > 16800) try std.testing.expect(d.loudest(y) < 1e-7);
            if (i < 8160) early += @reduce(.Add, y * y) else late += @reduce(.Add, y * y);
        }
        try std.testing.expect(early > 0 and late > 0);
        if (shape == 1 or shape == 5) try std.testing.expect(late > 4 * early);
        if (shape == 3) try std.testing.expect(early > 4 * late);
    }
}

test "Cut Bloom 80 clock divisions, stereo contours and gate plateau" {
    var v = defaults();
    v[14] = 4;
    try std.testing.expectApproxEqAbs(@as(f32, 375), duration(.{ .v = &v }, 120), 1e-4);
    v[14] = 6;
    try std.testing.expectEqual(@as(f32, 1200), duration(.{ .v = &v }, 60));
    var s = try init(std.testing.allocator, 48000);
    defer s.deinit(std.testing.allocator);
    v[4] = 100;
    v[9] = 100;
    v[12] = 100;
    s.begin(.{ .v = &v }, &.{ .rate = 48000 });
    const gate = s.last.?;
    try std.testing.expect(gate.envelope(0, 1) == 0 and gate.envelope(0.6, 1) == 1);
    try std.testing.expect(gate.envelope(0.99, 1) < 0.5);
    for ([_]usize{ 1, 5 }) |shape| {
        v[0] = @floatFromInt(shape);
        s.begin(.{ .v = &v }, &.{ .rate = 48000 });
        var active = [2]usize{ 0, 0 };
        for (s.taps) |tap| inline for (0..2) |c| {
            if (tap.gain[c] != 0) active[c] += 1;
        };
        try std.testing.expect(if (shape == 1) active[0] > active[1] else active[1] > active[0]);
    }
}

test "Cut Bloom 80 overlapping hits keep their own response at block boundaries" {
    const a = std.testing.allocator;
    var s = try init(a, 48000);
    defer s.deinit(a);
    const reference = try a.alloc(Pair, 12000);
    defer a.free(reference);
    var v = defaults();
    v[1] = 150;
    const clock = d.Clock{ .rate = 48000 };
    s.begin(.{ .v = &v }, &clock);
    for (reference, 0..) |*y, i| y.* = s.tick(d.both(if (i == 0) 0.25 else 0), d.both(0), 0);
    const gap = 1641;
    for (0..reference.len) |i| {
        if (i % 37 == 0) s.begin(.{ .v = &v }, &clock);
        const actual = s.tick(d.both(if (i == 0 or i == gap) 0.25 else 0), d.both(0), 0);
        const expected = reference[i] + if (i >= gap) reference[i - gap] else d.both(0);
        try std.testing.expect(d.loudest(actual - expected) < 1e-6);
    }
}

test "Cut Bloom 80 extreme controls and all word paths produce finite stereo output" {
    var v = defaults();
    v[0] = 5;
    v[1] = 60;
    v[3] = 0;
    v[4] = 100;
    v[8] = 80;
    v[10] = 300;
    v[11] = 100;
    v[12] = 100;
    v[13] = -100;
    for (0..3) |word| {
        v[15] = @floatFromInt(word);
        var s = try init(std.testing.allocator, 384000);
        defer s.deinit(std.testing.allocator);
        s.begin(.{ .v = &v }, &.{ .rate = 384000 });
        var energy = d.both(0);
        for (0..30000) |i| {
            const y = s.tick(d.both(if (i == 0) 0.5 else 0), d.both(0), -0.6);
            energy += y * y;
        }
        try std.testing.expect(@reduce(.Min, energy) > 0 and std.math.isFinite(@reduce(.Add, energy)));
    }
}
