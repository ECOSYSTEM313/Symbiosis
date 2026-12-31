//! Hush against sounds and noises that are known apart from each other.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const rate = 48000;
const late = fx.spectrum.delay;

const Material = enum { plucks, pad, speech, beat };
/// Music and the like, eight seconds of it.
fn fill(x: []Pair, what: Material) void {
    var prng = std.Random.DefaultPrng.init(4);
    const r = prng.random();
    @memset(x, both(0));
    switch (what) {
        .plucks, .pad => {
            const long: f32 = if (what == .pad) 3.6 else 0.5;
            const every: usize = if (what == .pad) rate * 4 else rate / 4;
            var at: usize = rate / 2;
            while (at < x.len) : (at += every) for (0..if (what == .pad) 4 else 1) |_| {
                const hz = 110 * @exp2(@as(f32, @floatFromInt(r.uintLessThan(u32, 30))) / 12);
                for (x[at..@min(x.len, at + every)], 0..) |*y, i| {
                    const s = @as(f32, @floatFromInt(i)) / rate;
                    const env = if (what == .pad) @min(1, s / 0.3) * std.math.clamp((long - s) / 0.3, 0, 1) * 0.3 else @min(1, s / 0.003) * @exp(-s * 6);
                    for (1..9) |h| {
                        const f = @as(f32, @floatFromInt(h));
                        y.* += both(0.25 * env / f * @sin(std.math.tau * @mod(hz * f * s, 1)));
                    }
                }
            };
        },
        .speech => for (x, 0..) |*y, i| {
            // A buzz whose pitch and vowel wander, in syllables.
            const s = @as(f32, @floatFromInt(i)) / rate;
            const env = @max(0, @sin(std.math.tau * 2.3 * s)) * @as(f32, if (@mod(s, 2) < 1.4) 1 else 0);
            const phase = @mod(130 * s + 1.5 * @sin(std.math.tau * 0.7 * s), 1);
            for (1..24) |h| {
                const f = @as(f32, @floatFromInt(h));
                const near = (f * 130 - 700 - 400 * @sin(std.math.tau * 1.1 * s)) / 300;
                y.* += both(0.2 * env * (0.15 + @exp(-near * near)) * @sin(std.math.tau * @mod(phase * f, 1)));
            }
        },
        .beat => for (x, 0..) |*y, i| {
            const s = @mod(@as(f32, @floatFromInt(i)) / rate, 0.5);
            const hit = @mod(@as(f32, @floatFromInt(i)) / rate, 0.25);
            y.* = both(0.5 * @exp(-s * 20) * @sin(std.math.tau * (55 * s + 3 * (1 - @exp(-s * 40)))) + 0.15 * r.floatNorm(f32) * @exp(-hit * 60));
        },
    }
}
fn run(settings: []const struct { []const u8, i32 }, x: []const Pair, y: []Pair) !void {
    var r = try t.Rig.init(.denoiser);
    defer r.deinit();
    for (settings) |v| r.set(v[0], v[1]);
    r.run(x, y, .{});
}
fn decibels(x: f64) f64 {
    return 10 * @log10(@max(1e-20, x));
}
/// Of the seconds in which it knows the noise, how far what comes out is from the clean
/// sound, against how far the noisy one was, in dB.
const Result = struct { won: f64, lost: f64, quiet: f64 };
fn measure(what: Material, under: f32) !Result {
    const n = 8 * rate;
    var all: [4][]Pair = undefined;
    for (&all) |*x| x.* = try alloc.alloc(Pair, n);
    defer for (all) |x| alloc.free(x);
    const clean, const noisy, const out, const alone = all;
    fill(clean, what);
    var loud: f64 = 0;
    for (clean) |x| loud += @reduce(.Add, x * x);
    const level: f32 = @floatCast(@sqrt(loud / @as(f64, @floatFromInt(2 * n))) * std.math.pow(f64, 10, -@as(f64, under) / 20));
    var prng = std.Random.DefaultPrng.init(12);
    const r = prng.random();
    for (noisy, clean) |*y, x| y.* = x + Pair{ r.floatNorm(f32), r.floatNorm(f32) } * both(level);
    try run(&.{}, noisy, out);
    // The clean sound by itself has to come through as it is.
    try run(&.{}, clean, alone);
    var before: f64 = 0;
    var after: f64 = 0;
    var whole: f64 = 0;
    var bent: f64 = 0;
    var still: f64 = 0;
    for (2 * rate..n - late) |i| {
        before += @reduce(.Add, (noisy[i] - clean[i]) * (noisy[i] - clean[i]));
        const e = out[i + late] - clean[i];
        after += @reduce(.Add, e * e);
        whole += @reduce(.Add, clean[i] * clean[i]);
        const f = alone[i + late] - clean[i];
        bent += @reduce(.Add, f * f);
        still += @reduce(.Add, out[i + late] * out[i + late]);
    }
    return .{ .won = decibels(before / after), .lost = decibels(bent / whole), .quiet = decibels(still / whole) };
}
test "hiss goes, and the music stays" {
    // What it reaches with the noise 10 and 20 dB below the music, and a little less than that.
    for ([_]struct { Material, f64, f64 }{ .{ .plucks, 9, 9 }, .{ .speech, 10, 9.5 }, .{ .pad, 8, 3.5 }, .{ .beat, 4.5, 2 } }) |want| for ([_]f32{ 10, 20 }, [_]f64{ want[1], want[2] }) |under, least| {
        const got = try measure(want[0], under);
        errdefer std.debug.print("{t} {d} dB: {d:.1} dB closer, clean one off by {d:.1} dB, as loud as {d:.2} dB\n", .{ want[0], under, got.won, got.lost, got.quiet });
        try expect(got.won > least and got.lost < -24 and @abs(got.quiet) < 0.5);
    };
}
/// Six seconds of hiss, and what comes out for it.
const Hiss = struct {
    x: []Pair,
    y: []Pair,
    fn init() !Hiss {
        const x = try alloc.alloc(Pair, 6 * rate);
        errdefer alloc.free(x);
        const h = Hiss{ .x = x, .y = try alloc.alloc(Pair, x.len) };
        t.hiss(x, 3, 0.05);
        return h;
    }
    fn deinit(h: Hiss) void {
        alloc.free(h.x);
        alloc.free(h.y);
    }
    fn fell(h: Hiss) f32 {
        return 20 * @log10(t.power(h.x[3 * rate ..]) / t.power(h.y[3 * rate ..]));
    }
};
test "noise alone sinks as the knob says, evenly and without twitter" {
    const h = try Hiss.init();
    defer h.deinit();
    // Far down some of it always slips through, so there it is less than was asked for.
    for ([_]i32{ 0, 10, 20 }, [_]f32{ 0, 9, 13 }) |db, least| {
        try run(&.{.{ "REDUCE DB", db }}, h.x, h.y);
        errdefer std.debug.print("asked for {d} dB, got {d:.2}\n", .{ db, h.fell() });
        try expect(h.fell() > least - 0.1 and h.fell() < @as(f32, @floatFromInt(db)) + 0.1);
        // Twitter is a level that jumps about. Noise by itself has very little of that.
        var low: f32 = 1;
        var high: f32 = 0;
        var i: usize = 3 * rate;
        while (i + 2400 <= h.y.len) : (i += 2400) {
            const p = t.power(h.y[i..][0..2400]);
            low = @min(low, p);
            high = @max(high, p);
        }
        try expect(20 * @log10(high / low) < 1.5);
    }
}
test "what is taken away and what stays are the whole again" {
    const h = try Hiss.init();
    defer h.deinit();
    fill(h.y, .speech);
    for (h.x, h.y) |*x, y| x.* += y;
    try run(&.{}, h.x, h.y);
    const other = try alloc.alloc(Pair, h.x.len);
    defer alloc.free(other);
    try run(&.{.{ "HEAR", 1 }}, h.x, other);
    for (h.x[0 .. h.x.len - late], h.y[late..], other[late..]) |x, a, b| try expect(d.loudest(a + b - x) < 1e-4);
}
test "a hum goes only if somebody asks for that, and a chord that lasts never does otherwise" {
    const h = try Hiss.init();
    defer h.deinit();
    t.sine(h.x, 100, 0.2);
    try run(&.{}, h.x, h.y);
    try expect(h.fell() < 0.3);
    try run(&.{.{ "WHAT", 1 }}, h.x, h.y);
    try expect(h.fell() > 10);
}
test "what it holds it knows for good, and silence teaches it nothing" {
    const h = try Hiss.init();
    defer h.deinit();
    // Two seconds of hiss, and then a loud one. Who holds the first does not take the second.
    for (h.x[2 * rate ..]) |*x| x.* *= both(10);
    for ([_]bool{ false, true }) |hold| {
        var r = try t.Rig.init(.denoiser);
        defer r.deinit();
        r.run(h.x[0 .. 2 * rate], h.y[0 .. 2 * rate], .{});
        r.set("HOLD", @intFromBool(hold));
        r.run(h.x[2 * rate ..], h.y[2 * rate ..], .{});
        const last = 20 * @log10(t.power(h.x[5 * rate ..]) / t.power(h.y[5 * rate ..]));
        try expect(if (hold) last < 1 else last > 10);
    }
    // After four seconds of nothing the hiss is the same as before.
    t.hiss(h.x, 3, 0.05);
    @memset(h.x[rate..5 * rate], both(0));
    try run(&.{}, h.x, h.y);
    try expect(20 * @log10(t.power(h.x[rate / 2 * 11 ..]) / t.power(h.y[rate / 2 * 11 ..])) > 9);
}
