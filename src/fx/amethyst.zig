//! Amethyst: makes one sound of two. Both are taken apart into a thousand narrow bands,
//! and what comes out has something of each: the voice of one on the tone of the other,
//! a blend that lies between them, or only what they have in common. Without a second
//! sound it works on the first with itself, and then **SHIFT** moves the voice of a sound
//! and leaves its notes where they are.
const std = @import("std");
const d = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Amethyst = @This();
const bins = spectrum.bins;

pub const Mode = enum {
    voice,
    morph,
    common,
    keep,
    carve,
    phases,
    pub const names = [_][]const u8{ "Voice", "Morph", "Common", "Keep", "Carve", "Phases" };
};
pub const info = d.Info{ .name = "Amethyst", .what = "Spectral cross", .words = "spectrum cross synthesis morph vocoder formant shift hybrid pvs phase vocoder stencil mask csound two sounds", .side = "Other", .cv = "Blend", .mix = 100, .params = &.{
    d.choice("MODE", &Mode.names, 0),   d.knob("BLEND", 100),             d.range("SHIFT", -24, 24, 0),
    d.curved("WIDE HZ", 50, 2000, 300), d.curved("SLOW MS", 1, 4000, 10), d.knob("FLAT", 100),
    d.range("OVER DB", -60, 0, -30),    d.tenths("OUT DB", -240, 240, 0),
} };

const Row = [bins]Pair;

stream: *spectrum.Stream,
/// How strong each band of the other one is, as slow as it was asked for.
other: *[3]Row,
mode: Mode = .voice,
blend: f32 = 1,
push: f32 = 0,
sided: bool = false,
shift: f32 = 1,
wide: f32 = 12,
follow: f32 = 1,
flat: f32 = 1,
over: f32 = 0.03,
gain: f32 = 1,

pub fn init(alloc: std.mem.Allocator, _: f32) !Amethyst {
    const stream = try spectrum.Stream.create(alloc);
    errdefer alloc.destroy(stream);
    const other = try alloc.create([3]Row);
    other.* = @splat(@splat(both(0)));
    return .{ .stream = stream, .other = other };
}
pub fn deinit(s: *Amethyst, alloc: std.mem.Allocator) void {
    alloc.destroy(s.stream);
    alloc.destroy(s.other);
}
pub fn begin(s: *Amethyst, p: Reader(info.params), c: *const Clock) void {
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    s.blend = p.part("BLEND");
    s.sided = c.sided;
    s.shift = @exp2(p.get("SHIFT") / 12);
    s.wide = @max(1, p.get("WIDE HZ") * spectrum.size / c.rate);
    // It only looks once in a hop.
    s.follow = d.reach(p.get("SLOW MS"), c.rate / spectrum.hop);
    s.flat = p.part("FLAT");
    s.over = p.gain("OVER DB");
    s.gain = p.gain("OUT DB");
}
/// The outline of a row of bands: the average around each, a little wider up high.
fn outline(row: *const Row, wide: f32, out: *Row) void {
    var sums: [bins + 1]@Vector(2, f64) = undefined;
    sums[0] = @splat(0);
    for (row, 0..) |v, i| sums[i + 1] = sums[i] + @as(@Vector(2, f64), v * v);
    for (out, 0..) |*y, k| {
        const reach: usize = @intFromFloat(@round(wide * 0.5 + 0.03 * @as(f32, @floatFromInt(k))) + 1);
        const low = k -| reach;
        const high = @min(bins, k + reach + 1);
        const many: @Vector(2, f64) = @splat(@floatFromInt(high - low));
        y.* = @sqrt(@max(both(0), @as(Pair, @floatCast((sums[high] - sums[low]) / many))));
    }
}
/// Between the bands of a row that is moved up or down.
fn moved(row: *const Row, shift: f32, k: usize) Pair {
    if (shift == 1) return row[k];
    const at = @as(f32, @floatFromInt(k)) / shift;
    if (at >= bins - 1) return both(0);
    const i: usize = @intFromFloat(at);
    return row[i] + (row[i + 1] - row[i]) * both(at - @floor(at));
}
fn change(s: *Amethyst, main: *spectrum.Bins, side: *const spectrum.Bins) void {
    const blend = std.math.clamp(s.blend + s.push, 0, 1);
    var own: Row = undefined;
    const slow = &s.other[0];
    // The phases of the other, as long as 1.
    const there = if (s.sided) side else main;
    var top = both(0);
    for (&own, slow, 0..) |*o, *y, k| {
        o.* = spectrum.magnitude(main, k);
        const b = if (s.sided) spectrum.magnitude(side, k) else o.*;
        y.* += (b - y.*) * both(s.follow);
        y.* = @select(f32, y.* > both(1e-7), y.*, both(0));
        top = @max(top, y.*);
    }
    const shape = &s.other[1];
    const mine = &s.other[2];
    if (s.mode == .voice or s.mode == .common) {
        outline(slow, s.wide, shape);
        outline(&own, s.wide, mine);
    }
    const nothing = both(spectrum.full * 1e-6);
    for (0..bins) |k| {
        const x = Pair2{ main.re[k], main.im[k] };
        const m = own[k];
        const o = moved(slow, s.shift, k);
        var y = x;
        switch (s.mode) {
            .voice => {
                // Takes off its own outline, as far as it is asked to, and puts on the other.
                const old = mine[k];
                const middle = both(@reduce(.Add, old) * 0.5);
                const under = @max(nothing, lerp(@max(middle, nothing), old, s.flat));
                y = times(x, @min(both(100), moved(shape, s.shift, k) / under));
            },
            .common => {
                // As loud as the two on average, and strong only where both are.
                y = times(x, @min(both(30), o / @max(nothing, @sqrt(@max(both(0), shape[k] * mine[k])))));
            },
            .morph => {
                const z = Pair2{ there.re[k], there.im[k] };
                const b = both(blend);
                const a = both(1 - blend);
                // Between the two in steps of the same ratio, and never far under the weaker.
                const low = nothing * both(0.1);
                const strong = @exp(@log(@max(m, low)) * a + @log(@max(o, low)) * b);
                const re = x[0] * a + z[0] * b;
                const im = x[1] * a + z[1] * b;
                const sum = @sqrt(re * re + im * im);
                const g = @select(f32, strong > nothing, strong / @max(sum, both(1e-9)), both(0));
                y = .{ re * g, im * g };
            },
            .keep, .carve => {
                const line = @max(nothing, top * both(s.over));
                // Six dB to both sides of the line, so that nothing flickers.
                const over = @min(both(1), @max(both(0), (o / line - both(0.5)) / both(1.5)));
                y = times(x, if (s.mode == .keep) over else both(1) - over);
            },
            .phases => {
                const z = Pair2{ there.re[k], there.im[k] };
                const size = spectrum.magnitude(there, k);
                const g = @select(f32, size > both(1e-9), m / @max(size, both(1e-9)), both(0));
                y = .{ z[0] * g, z[1] * g };
            },
        }
        if (s.mode != .morph) {
            y[0] = lerp(x[0], y[0], blend);
            y[1] = lerp(x[1], y[1], blend);
        }
        main.re[k] = y[0];
        main.im[k] = y[1];
    }
}
const Pair2 = [2]Pair;
fn times(x: Pair2, g: Pair) Pair2 {
    return .{ x[0] * g, x[1] * g };
}
fn lerp(a: Pair, b: Pair, t: f32) Pair {
    return a + (b - a) * both(t);
}
pub fn tick(s: *Amethyst, x: Pair, side: Pair, cv: f32) Pair {
    s.push = cv;
    return s.stream.tick(x, side, s.sided, s, change) * both(s.gain);
}
pub fn dry(s: *const Amethyst, _: Pair) Pair {
    return s.stream.dry();
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return spectrum.delay;
}
