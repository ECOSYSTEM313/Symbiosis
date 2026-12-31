//! Sounds that are made here, so that every note in them is known.
const std = @import("std");
const root = @import("root.zig");
const tone = root.tone;
const Live = root.Live;
const Frame = root.Frame;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const approx = std.testing.expectApproxEqAbs;

const Want = struct { start: f64, long: f64, pitch: f64, loud: f32 = 0.5 };
/// Adds a note with a few partials that die away, like a string.
fn pluck(out: []Frame, rate: f64, n: Want, falls: f64) void {
    const hz = tone.hertzOf(n.pitch);
    const from: usize = @intFromFloat(n.start * rate);
    const count: usize = @intFromFloat((n.long + 0.02) * rate);
    for (0..count) |i| {
        if (from + i >= out.len) return;
        const t = @as(f64, @floatFromInt(i)) / rate;
        const env = @min(1, t / 0.004) * @exp(-t * falls) * std.math.clamp((n.long + 0.02 - t) / 0.02, 0, 1);
        var x: f64 = 0;
        for (1..9) |k| {
            const f = @as(f64, @floatFromInt(k));
            if (f * hz > 0.45 * rate) break;
            x += @sin(2 * std.math.pi * f * hz * t) * @exp(-0.35 * f) * @exp(-t * f * falls * 0.4);
        }
        out[from + i] += @splat(@floatCast(x * env * n.loud));
    }
}
fn silence(seconds: f64, rate: f64) ![]Frame {
    const x = try alloc.alloc(Frame, @intFromFloat(seconds * rate));
    @memset(x, @splat(0));
    return x;
}
/// A drum: a sine that falls, and noise that is either all there is or only its top.
fn thump(out: []Frame, rate: f64, at: f64, kind: enum { kick, snare, hat }, r: std.Random) void {
    const from: usize = @intFromFloat(at * rate);
    var old: f32 = 0;
    var phase: f64 = 0;
    for (out[from..@min(out.len, from + @as(usize, @intFromFloat(0.2 * rate)))], 0..) |*x, i| {
        const t = @as(f64, @floatFromInt(i)) / rate;
        const white = r.floatNorm(f32) * 0.25;
        defer old = white;
        const y: f64 = switch (kind) {
            .kick => blk: {
                phase += (50 + 110 * @exp(-t * 40)) / rate;
                break :blk @sin(2 * std.math.pi * phase) * @exp(-t * 18) * 0.9;
            },
            .snare => (@sin(2 * std.math.pi * 190 * t) * 0.35 + white * 1.2) * @exp(-t * 25),
            .hat => (white - old) * @exp(-t * 60) * 0.6,
        };
        x.* += @splat(@floatCast(y));
    }
}
/// How many of the wanted notes are there, and how many others.
fn compare(got: []const root.Note, want: []const Want, sense: f32) struct { usize, usize } {
    var right: usize = 0;
    var all: usize = 0;
    for (got) |*n| all += @intFromBool(root.counts(n, sense));
    for (want) |w| for (got) |*n| {
        if (!root.counts(n, sense) or @as(f64, @floatFromInt(n.pitch)) != @round(w.pitch) or @abs(n.start - w.start) > 0.03) continue;
        right += 1;
        break;
    };
    return .{ right, all - right };
}
const tune = [_]Want{
    .{ .start = 0.2, .long = 0.3, .pitch = 57 },
    .{ .start = 0.5, .long = 0.3, .pitch = 60, .loud = 0.25 },
    .{ .start = 0.8, .long = 0.15, .pitch = 64 },
    .{ .start = 0.95, .long = 0.15, .pitch = 69 },
    .{ .start = 1.1, .long = 0.4, .pitch = 45 },
    .{ .start = 1.6, .long = 0.3, .pitch = 81, .loud = 0.3 },
    // The same key twice.
    .{ .start = 2.0, .long = 0.25, .pitch = 52 },
    .{ .start = 2.25, .long = 0.25, .pitch = 52 },
};
test "a melody becomes the notes that were played, at any rate and on one side alone" {
    for ([_]f64{ 44100, 48000, 96000 }) |rate| for ([_]Frame{ .{ 1, 1 }, .{ 0, 1 }, .{ 1, -1 } }) |sides| {
        const x = try silence(2.8, rate);
        defer alloc.free(x);
        for (tune) |n| pluck(x, rate, n, 3);
        for (x) |*f| f.* *= sides;
        var watch = root.Watch{};
        var got = try root.listen(alloc, x, rate, .melody, &watch);
        defer got.deinit(alloc);
        const right, const extra = compare(got.notes, &tune, 0.5);
        errdefer for (got.notes) |n| std.debug.print("{d:.3} {d:.3} {d} {d} {d:.2}\n", .{ n.start, n.end, n.pitch, n.velocity, n.sure });
        try equal(tune.len, right);
        try equal(0, extra);
        try approx(0, got.tuning, 0.03);
        // Half as loud is played more softly.
        try expect(got.notes[1].velocity + 10 < got.notes[0].velocity);
        for (got.notes[0 .. got.notes.len - 1], got.notes[1..]) |a, b| try expect(a.start < b.start and a.end > a.start and a.end <= b.start + 0.001);
        for (got.line) |p| try expect(p.pitch > 40 and p.pitch < 90);
    };
}
test "a sound that is out of tune is put on its keys as a whole" {
    const x = try silence(2.8, 48000);
    defer alloc.free(x);
    for (tune) |n| {
        var m = n;
        m.pitch += 0.34;
        pluck(x, 48000, m, 3);
    }
    var watch = root.Watch{};
    var got = try root.listen(alloc, x, 48000, .melody, &watch);
    defer got.deinit(alloc);
    try approx(0.34, got.tuning, 0.03);
    try equal(tune.len, compare(got.notes, &tune, 0.5)[0]);
}
test "a voice that swings stays one note, and its line shows how" {
    const rate = 48000;
    const x = try silence(1.5, rate);
    defer alloc.free(x);
    var phase: f64 = 0;
    for (x[4800..67200], 0..) |*f, i| {
        const t = @as(f64, @floatFromInt(i)) / rate;
        phase += tone.hertzOf(62 + 0.35 * @sin(2 * std.math.pi * 5.5 * t)) / rate;
        f.* = @splat(@floatCast(0.4 * (@sin(2 * std.math.pi * phase) + 0.4 * @sin(4 * std.math.pi * phase))));
    }
    var watch = root.Watch{};
    var got = try root.listen(alloc, x, rate, .melody, &watch);
    defer got.deinit(alloc);
    try equal(1, got.notes.len);
    try equal(62, got.notes[0].pitch);
    var low: f32 = 100;
    var high: f32 = 0;
    for (got.line) |p| if (p.at > 0.2 and p.at < 1.3) {
        low = @min(low, p.pitch);
        high = @max(high, p.pitch);
    };
    try approx(0.6, high - low, 0.12);
}
test "chords become all of their notes, and nearly nothing else" {
    const roots = [_]f64{ 48, 53, 55, 45, 50 };
    var want: [roots.len * 4]Want = undefined;
    for (roots, 0..) |r, i| for ([_]f64{ 0, 7, 16, 24 + 3 }, 0..) |up, k| {
        want[4 * i + k] = .{ .start = 0.3 + 0.6 * @as(f64, @floatFromInt(i)), .long = 0.55, .pitch = r + up, .loud = 0.2 };
    };
    const x = try silence(3.6, 48000);
    defer alloc.free(x);
    for (want) |n| pluck(x, 48000, n, 2);
    var watch = root.Watch{};
    var got = try root.listen(alloc, x, 48000, .chords, &watch);
    defer got.deinit(alloc);
    const right, const extra = compare(got.notes, &want, 0.5);
    errdefer std.debug.print("{d} of {d}, {d} extra\n", .{ right, want.len, extra });
    try expect(right >= 17 and extra <= 2);
    // Whoever wants to hear more gets more, and never less.
    var before: usize = 0;
    for ([_]f32{ 0, 0.2, 0.4, 0.6, 0.8, 1 }) |sense| {
        var n: usize = 0;
        for (got.notes) |*y| n += @intFromBool(root.counts(y, sense));
        try expect(n >= before);
        before = n;
    }
    try equal(got.notes.len, before);
}
test "a beat becomes kicks, snares and hats" {
    var prng = std.Random.DefaultPrng.init(3);
    const r = prng.random();
    const x = try silence(4.3, 48000);
    defer alloc.free(x);
    var want: [32]Want = undefined;
    for (&want, 0..) |*w, i| {
        const at = 0.2 + 0.125 * @as(f64, @floatFromInt(i));
        w.* = .{ .start = at, .long = 0.1, .pitch = switch (i % 8) {
            0, 3 => root.kick,
            4 => root.snare,
            else => root.closed_hat,
        } };
        thump(x, 48000, at, switch (i % 8) {
            0, 3 => .kick,
            4 => .snare,
            else => .hat,
        }, r);
    }
    var watch = root.Watch{};
    var got = try root.listen(alloc, x, 48000, .hits, &watch);
    defer got.deinit(alloc);
    const right, const extra = compare(got.notes, &want, 0.5);
    errdefer std.debug.print("{d} right, {d} extra\n", .{ right, extra });
    try expect(right >= 30 and extra <= 4);
    for (got.notes) |n| for (want) |w| if (@abs(n.start - w.start) < 0.02) try approx(w.start, n.start, 0.004);
}
test "silence, a click, noise and broken numbers are no reason to stumble" {
    var prng = std.Random.DefaultPrng.init(8);
    const r = prng.random();
    for ([_]usize{ 0, 1, 7, 600, 5000, 60000 }) |n| for (0..4) |kind| {
        const x = try alloc.alloc(Frame, n);
        defer alloc.free(x);
        for (x, 0..) |*f, i| f.* = switch (kind) {
            0 => @splat(0),
            1 => @splat(if (i == n / 2) 1 else 0),
            2 => .{ r.floatNorm(f32), r.floatNorm(f32) },
            else => .{ if (i % 97 == 0) std.math.nan(f32) else r.float(f32), if (i % 89 == 0) std.math.inf(f32) else 0 },
        };
        for (std.enums.values(root.Way)) |way| {
            var watch = root.Watch{};
            var got = try root.listen(alloc, x, 48000, way, &watch);
            defer got.deinit(alloc);
            if (kind == 0) try equal(0, got.notes.len);
            for (got.notes) |m| try expect(m.end >= m.start and m.start >= 0 and m.sure >= 0 and m.sure <= 1 and m.velocity > 0);
        }
        var live = Live.init(48000);
        for (x) |f| for (live.push(f[0])) |e| try expect(kind != 0 and e.pitch < 128);
    };
}
test "who does not want to wait any more does not have to, and nothing is lost on the way" {
    const x = try silence(1, 48000);
    defer alloc.free(x);
    pluck(x, 48000, tune[0], 3);
    for (std.enums.values(root.Way)) |way| {
        var watch = root.Watch{ .enough = .init(true) };
        try std.testing.expectError(error.Enough, root.listen(alloc, x, 48000, way, &watch));
    }
    for (std.enums.values(root.Way)) |way| try std.testing.checkAllAllocationFailures(alloc, struct {
        fn f(a: std.mem.Allocator, sound: []const Frame, w: root.Way) !void {
            var watch = root.Watch{};
            var got = try root.listen(a, sound, 48000, w, &watch);
            got.deinit(a);
        }
    }.f, .{ x[0..24000], way });
}

/// What the live one tells, with the frame at which it did.
const Told = struct { at: usize, e: Live.Event };
fn follow(live: *Live, x: []const Frame, out: *std.ArrayList(Told)) !void {
    var down: usize = 0;
    for (x, 0..) |f, i| for (live.push((f[0] + f[1]) / 2)) |e| {
        // One key at a time, and each is let go of.
        if (e.on) down += 1 else down -= 1;
        try expect(down <= 1);
        try out.append(alloc, .{ .at = i, .e = e });
    };
}
test "who plays along hears each note soon, and learns when it really was" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const x = try silence(2.8, rate);
        defer alloc.free(x);
        for (tune) |n| pluck(x, rate, n, 3);
        var live = Live.init(rate);
        var out: std.ArrayList(Told) = .empty;
        defer out.deinit(alloc);
        try follow(&live, x, &out);
        var n: usize = 0;
        errdefer for (out.items) |y| std.debug.print("{d:.3} {}\n", .{ @as(f64, @floatFromInt(y.at)) / rate, y.e });
        for (out.items) |y| if (y.e.on) {
            try expect(n < tune.len);
            try equal(tune[n].pitch, @as(f64, @floatFromInt(y.e.pitch)));
            const at = @as(f64, @floatFromInt(y.at)) / rate - tune[n].start;
            try expect(at > 0 and at < 0.09);
            try approx(at, @as(f64, @floatFromInt(y.e.late)) / rate, 0.025);
            n += 1;
        };
        try equal(tune.len, n);
        try expect(live.key == null);
    }
}
test "what is too quiet is nothing, and letting go lets go" {
    const x = try silence(1, 48000);
    defer alloc.free(x);
    pluck(x, 48000, .{ .start = 0.1, .long = 0.8, .pitch = 60, .loud = 0.01 }, 0);
    var live = Live.init(48000);
    live.set.floor = -30;
    var out: std.ArrayList(Told) = .empty;
    defer out.deinit(alloc);
    try follow(&live, x[0..30000], &out);
    try equal(0, out.items.len);
    live.set.floor = -70;
    try follow(&live, x[0..30000], &out);
    try equal(1, out.items.len);
    try equal(1, live.quiet().len);
    try equal(0, live.quiet().len);
}
test "somebody who beats on a table plays drums" {
    var prng = std.Random.DefaultPrng.init(5);
    const x = try silence(2.4, 48000);
    defer alloc.free(x);
    const kinds = [_]u7{ root.kick, root.closed_hat, root.snare, root.closed_hat, root.kick, root.kick, root.snare, root.closed_hat };
    for (kinds, 0..) |k, i| thump(x, 48000, 0.2 + 0.25 * @as(f64, @floatFromInt(i)), if (k == root.kick) .kick else if (k == root.snare) .snare else .hat, prng.random());
    var live = Live.init(48000);
    live.set.ear = .beats;
    var out: std.ArrayList(Told) = .empty;
    defer out.deinit(alloc);
    try follow(&live, x, &out);
    var n: usize = 0;
    for (out.items) |y| if (y.e.on) {
        try expect(n < kinds.len and y.e.drum);
        try equal(kinds[n], y.e.pitch);
        try approx(0.2 + 0.25 * @as(f64, @floatFromInt(n)), @as(f64, @floatFromInt(y.at - y.e.late)) / 48000, 0.01);
        n += 1;
    };
    try equal(kinds.len, n);
}
test "a bass line becomes its notes, and a slide lasts into the next one" {
    const rate = 48000;
    const x = try silence(3.0, rate);
    defer alloc.free(x);
    // Two notes of their own, then one that slides into another.
    const keys = [_]struct { at: f64, long: f64, from: f64, to: f64 }{
        .{ .at = 0.2, .long = 0.3, .from = 28, .to = 28 },
        .{ .at = 0.7, .long = 0.3, .from = 33, .to = 33 },
        .{ .at = 1.2, .long = 0.4, .from = 31, .to = 31 },
        .{ .at = 1.6, .long = 0.4, .from = 31, .to = 38 },
    };
    var phase: f64 = 0;
    var now: f64 = 31;
    for (keys) |k| {
        const from: usize = @intFromFloat(k.at * rate);
        const count: usize = @intFromFloat(k.long * rate);
        // Only the last one begins where the one before it is.
        if (k.from == k.to) now = k.from;
        for (x[from..][0..count], 0..) |*f, i| {
            const t = @as(f64, @floatFromInt(i)) / rate;
            now += (k.to - now) * (1 - @exp(-1.0 / (0.025 * @as(f64, rate))));
            phase += tone.hertzOf(now) / rate;
            const fade: f64 = if (k.from == k.to) std.math.clamp((k.long - t) / 0.02, 0, 1) * @min(1, t / 0.003) else 1;
            const tail: f64 = if (k.at == 1.2) 1 else std.math.clamp((k.long - t) / 0.02, 0, 1);
            f.* = @splat(@floatCast(0.4 * (@sin(2 * std.math.pi * phase) + 0.3 * @sin(4 * std.math.pi * phase)) * (if (k.at == 1.2) @min(1, t / 0.003) else fade * tail)));
        }
    }
    var watch = root.Watch{};
    var got = try root.listen(alloc, x, rate, .bass, &watch);
    defer got.deinit(alloc);
    errdefer for (got.notes) |n| std.debug.print("{d:.3} {d:.3} {d}\n", .{ n.start, n.end, n.pitch });
    try equal(4, got.notes.len);
    for (got.notes, [_]u7{ 28, 33, 31, 38 }) |n, key| try equal(key, n.pitch);
    // The steps end before the next begins, and the slide does not.
    try expect(got.notes[0].end <= got.notes[1].start and got.notes[1].end <= got.notes[2].start);
    try expect(got.notes[2].end > got.notes[3].start + 0.02);
}
