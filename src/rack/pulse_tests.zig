//! Songs that are made up, so that everybody knows where their beats are.
const std = @import("std");
const Pulse = @import("pulse.zig");
const Pair = @Vector(2, f32);
const testing = std.testing;
const expect = testing.expect;
const alloc = testing.allocator;
const debug = false;

pub const Style = enum { house, rock, hiphop, jungle, ballad };
pub const Song = struct {
    style: Style = .house,
    bpm: f64 = 124,
    seconds: f64 = 40,
    rate: f32 = 44100,
    /// Silence before the first beat.
    before: f64 = 0,
    /// How far the tempo goes up and down, as a share of it, over so many beats.
    drift: f64 = 0,
    wave: f64 = 64,
    /// How far each drum may be from its place, in seconds.
    loose: f64 = 0,
    /// Beats without any drums, from and to.
    pause: [2]usize = .{ 0, 0 },
    music: f32 = 0.12,
};
pub const Made = struct {
    frames: []Pair,
    beats: []f64,
    pub fn deinit(m: Made) void {
        alloc.free(m.frames);
        alloc.free(m.beats);
    }
};
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
fn add(frames: []Pair, at: f64, rate: f32, kind: Pulse.Kind, loud: f32, random: std.Random) void {
    const from: usize = @intFromFloat(@max(0, @round(at)));
    const long: usize = @intFromFloat(rate * @as(f32, if (kind == .kick) 0.25 else if (kind == .snare) 0.16 else 0.04));
    var turn: f32 = 0;
    var last: f32 = 0;
    for (0..long) |i| {
        if (from + i >= frames.len) return;
        const t = @as(f32, @floatFromInt(i)) / rate;
        const n = random.float(f32) * 2 - 1;
        const high = n - last;
        last = n;
        const y = switch (kind) {
            .kick => blk: {
                turn += (48 + 160 * @exp(-t * 40)) / rate;
                break :blk @sin(turn * 2 * std.math.pi) * @exp(-t * 14) + 0.25 * high * @exp(-t * 500);
            },
            .snare => 0.5 * @sin(t * 190 * 2 * std.math.pi) * @exp(-t * 25) + 0.35 * (n + high) * @exp(-t * 28),
            .hat, .other => 0.3 * high * @exp(-t * 90),
        };
        frames[from + i] += @splat(y * loud);
    }
}
pub fn make(song: Song) !Made {
    var prng = std.Random.DefaultPrng.init(7);
    const random = prng.random();
    const frames = try alloc.alloc(Pair, @intFromFloat(song.seconds * song.rate));
    errdefer alloc.free(frames);
    @memset(frames, @splat(0));
    var beats: std.ArrayList(f64) = .empty;
    errdefer beats.deinit(alloc);
    var at = song.before * song.rate;
    var i: usize = 0;
    while (at < fl(frames.len)) : (i += 1) {
        try beats.append(alloc, at);
        const bpm = song.bpm * (1 + song.drift * @sin(fl(i) / song.wave * 2 * std.math.pi));
        const long = 60 * song.rate / bpm;
        const quiet = i >= song.pause[0] and i < song.pause[1];
        const S = struct {
            fn off(s: Song, r: std.Random) f64 {
                return s.loose * s.rate * (r.float(f64) * 2 - 1);
            }
        };
        if (!quiet) {
            const n = i % 4;
            for (0..4) |q| {
                const place = at + long * fl(q) / 4;
                const hat = switch (song.style) {
                    .house => q == 2,
                    .rock, .ballad => q % 2 == 0,
                    .hiphop => q % 2 == 0 or q == 3 and n == 2,
                    .jungle => q % 2 == 0,
                };
                if (hat) add(frames, place + S.off(song, random), song.rate, .hat, if (q == 2 and song.style == .house) 0.6 else 0.4, random);
                const kick = switch (song.style) {
                    .house => q == 0,
                    .rock, .ballad => n % 2 == 0 and q == 0 or n == 2 and q == 2,
                    .hiphop => n == 0 and q == 0 or n == 1 and q == 3 or n == 2 and q == 2,
                    .jungle => n == 0 and q == 0 or n == 2 and q == 2,
                };
                if (kick) add(frames, place + S.off(song, random), song.rate, .kick, 0.8, random);
                if (q == 0 and n % 2 == 1) add(frames, place + S.off(song, random), song.rate, .snare, 0.6, random);
            }
        }
        // A bass and a chord that change with the bar.
        const root: f32 = ([_]f32{ 55, 41.2, 49, 36.7 })[i / 4 % 4];
        const from: usize = @intFromFloat(at);
        const to = @min(frames.len, @as(usize, @intFromFloat(at + long)));
        for (from..to) |k| {
            const t: f32 = @floatCast(fl(k) / song.rate);
            var y: f32 = 0;
            for ([_]f32{ 1, 4, 5, 6, 8 }, [_]f32{ 1.4, 0.5, 0.4, 0.4, 0.3 }) |m, loud| y += loud * @sin(2 * std.math.pi * @mod(root * m * t, 1));
            frames[k] += @splat(y * song.music);
        }
        at += long;
    }
    return .{ .frames = frames, .beats = try beats.toOwnedSlice(alloc) };
}
/// How far each beat that was found is from a real one, at most, in milliseconds. The
/// downbeats have to be the same ones.
fn compare(m: Made, p: *const Pulse, rate: f32) f64 {
    var worst: f64 = 0;
    for (p.beats, 0..) |b, i| {
        if (b < m.beats[0] - 1000 or b > m.beats[m.beats.len - 1] + 1000) continue;
        var least = std.math.inf(f64);
        var which: usize = 0;
        for (m.beats, 0..) |x, k| if (@abs(x - b) < least) {
            least = @abs(x - b);
            which = k;
        };
        if (debug and least / rate * 1000 > 9) std.debug.print("  beat {d} at {d:.2}: {d:.1} ms\n", .{ which, b / rate, least / rate * 1000 });
        worst = @max(worst, least / rate * 1000);
        if (i % 4 == p.one % 4 and which % 4 != 0 or i % 4 != p.one % 4 and which % 4 == 0) worst = @max(worst, 1000);
    }
    return worst;
}
test "a steady song has one tempo, and every beat is on its drum" {
    for ([_]Song{
        .{},
        .{ .style = .house, .bpm = 128, .before = 1.37, .seconds = 60, .pause = .{ 48, 80 } },
        .{ .style = .rock, .bpm = 92.37, .rate = 48000, .loose = 0.004 },
        .{ .style = .hiphop, .bpm = 86, .before = 0.4, .loose = 0.006 },
        .{ .style = .jungle, .bpm = 174, .seconds = 50 },
        .{ .style = .rock, .bpm = 140, .before = 0.02, .music = 0.25 },
    }) |song| {
        const m = try make(song);
        defer m.deinit();
        var p = (try Pulse.find(alloc, song.rate, m.frames, .{})) orelse return error.NoBeat;
        defer p.deinit();
        const far = compare(m, &p, song.rate);
        errdefer std.debug.print("{t} {d}: found {d:.3} steady {} one {d} sure {d:.2}, {d:.2} ms off\n", .{ song.style, song.bpm, p.tempo, p.steady, p.one, p.sure, far });
        try expect(p.steady);
        try testing.expectApproxEqAbs(song.bpm, p.tempo, 0.02);
        try expect(far < 4);
        if (debug) std.debug.print("{t} {d} sure {d:.2}\n", .{ song.style, song.bpm, p.sure });
        try expect(p.sure > Pulse.enough);
        // It begins where the song does.
        try testing.expectApproxEqAbs(m.beats[0] / song.rate, p.beats[p.begin()] / song.rate, 0.006);
    }
}
test "a drummer who speeds up and slows down is followed" {
    for ([_]Song{
        .{ .style = .rock, .bpm = 110, .drift = 0.03, .loose = 0.004, .seconds = 70 },
        .{ .style = .rock, .bpm = 96, .drift = 0.05, .wave = 90, .before = 0.8, .seconds = 70, .rate = 48000 },
        .{ .style = .house, .bpm = 122, .drift = 0.02, .wave = 120, .seconds = 90 },
    }) |song| {
        const m = try make(song);
        defer m.deinit();
        var p = (try Pulse.find(alloc, song.rate, m.frames, .{})) orelse return error.NoBeat;
        defer p.deinit();
        const far = compare(m, &p, song.rate);
        errdefer std.debug.print("{t} {d}: found {d:.3} steady {} one {d} sure {d:.2}, {d:.2} ms off\n", .{ song.style, song.bpm, p.tempo, p.steady, p.one, p.sure, far });
        try expect(!p.steady);
        try testing.expectApproxEqRel(song.bpm, p.tempo, 0.02);
        if (debug) std.debug.print("{t} {d} sure {d:.2} off {d:.1}\n", .{ song.style, song.bpm, p.sure, far });
        try expect(far < 14);
    }
}
test "kicks, snares and hats are told apart, to the millisecond" {
    const rate = 48000;
    const frames = try alloc.alloc(Pair, 4 * rate);
    defer alloc.free(frames);
    var prng = std.Random.DefaultPrng.init(3);
    @memset(frames, @splat(0));
    const kinds = [_]Pulse.Kind{ .kick, .hat, .snare, .hat, .kick, .kick, .snare, .hat };
    for (kinds, 0..) |k, i| add(frames, 5000 + fl(i) * 20000, rate, k, 0.7, prng.random());
    const hits = try Pulse.strikes(alloc, rate, frames);
    defer alloc.free(hits);
    try testing.expectEqual(kinds.len, hits.len);
    for (kinds, hits, 0..) |k, h, i| {
        errdefer std.debug.print("{d}: {t} heard as {t} at {d}\n", .{ i, k, h.kind, h.frame });
        try testing.expectEqual(k, h.kind);
        try testing.expectApproxEqAbs(5000 + fl(i) * 20000, fl(h.frame), 60);
    }
}
test "what has no beat has none, and somebody can say what it is" {
    const frames = try alloc.alloc(Pair, 20 * 44100);
    defer alloc.free(frames);
    @memset(frames, @splat(0));
    try expect(try Pulse.find(alloc, 44100, frames, .{}) == null);
    var prng = std.Random.DefaultPrng.init(5);
    for (frames, 0..) |*x, i| x.* = @splat(0.2 * @sin(@as(f32, @floatFromInt(i)) * 0.03));
    if (try Pulse.find(alloc, 44100, frames, .{})) |p_| {
        var p = p_;
        defer p.deinit();
        try expect(p.sure < Pulse.enough);
    }
    for (frames) |*x| x.* = @splat(prng.random().float(f32) - 0.5);
    if (try Pulse.find(alloc, 44100, frames, .{})) |p_| {
        var p = p_;
        defer p.deinit();
        errdefer std.debug.print("noise is sure to {d}\n", .{p.sure});
        try expect(p.sure < Pulse.enough);
    }
    try expect(try Pulse.find(alloc, 44100, frames[0..500], .{}) == null);
    // Half as fast, if somebody hears it that way.
    const m = try make(.{ .style = .rock, .bpm = 150 });
    defer m.deinit();
    var p = (try Pulse.find(alloc, 44100, m.frames, .{ .tempo = 75 })) orelse return error.NoBeat;
    defer p.deinit();
    errdefer std.debug.print("{d}\n", .{p.tempo});
    try testing.expectApproxEqAbs(75, p.tempo, 0.02);
}
