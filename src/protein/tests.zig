//! Tests of what a program does with sound.
const std = @import("std");
const Program = @import("code.zig");
const Run = @import("run.zig");
const Trial = @import("trial.zig");
const blocks = @import("blocks.zig");
const both = Run.both;
const testing = std.testing;
const rate = 48000;

fn make(text: []const u8) !*Run {
    var f = Program.Fault{};
    return Run.create(testing.allocator, Program.compile(testing.allocator, text, &f) catch |e| {
        std.debug.print("{d}: {s}\n", .{ f.line, f.text() });
        return e;
    }, rate, 1);
}
/// What comes out, with one value at every jack.
fn play(r: *Run, jacks: []const f32, out: []f32, size: usize) !void {
    var knobs: [Program.most_knobs]f32 = @splat(0);
    for (r.program.knobs[0..r.program.knob_count], knobs[0..r.program.knob_count]) |*k, *v| v.* = k.start;
    var at: usize = 0;
    while (at < out.len) {
        const n = @min(size, out.len - at);
        r.turn(&knobs, n);
        for (jacks, 0..) |v, i| @memset(r.input(i)[0..n], both(v));
        try testing.expect(r.go(0, &.{}, 0, n));
        for (out[at..][0..n], r.output()[0..n]) |*y, x| y.* = x[0];
        at += n;
    }
}
/// How often it goes up through the middle in a second.
fn tone(out: []const f32) f32 {
    var first: ?f32 = null;
    var last: f32 = 0;
    var n: f32 = 0;
    for (out[0 .. out.len - 1], out[1..], 0..) |a, b, i| if (a < 0 and b >= 0) {
        last = @as(f32, @floatFromInt(i)) + a / (a - b);
        if (first == null) first = last else n += 1;
    };
    return n * rate / (last - first.?);
}
fn loudness(out: []const f32) f32 {
    var sum: f64 = 0;
    for (out) |x| sum += x * x;
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(out.len))));
}
test "powers, sines and tangents are as good as they have to be" {
    var x: f32 = -20;
    while (x < 20) : (x += 0.0137) {
        try testing.expectApproxEqRel(@exp2(x), Run.exp2(both(x))[0], 2e-6);
        try testing.expectApproxEqAbs(@sin(@as(f64, x) * std.math.tau), Run.sine(both(x))[1], 1.5e-5);
        try testing.expectApproxEqAbs(std.math.tanh(x), Run.tanh(both(x))[0], 4e-5);
    }
}
test "every source is in tune, at every size of block" {
    var out: [24000]f32 = undefined;
    for ([_][]const u8{ "sine(pitch)", "saw(pitch)", "pulse(pitch, 0.3)", "tri(pitch)" }) |word| for ([_]f32{ -2, 0, 1.75 }) |pitch| {
        var buf: [100]u8 = undefined;
        const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nout = {s}", .{word}));
        defer r.destroy();
        try play(r, &.{ pitch, 1, 0, 0 }, &out, 64);
        try testing.expectApproxEqRel(261.625565 * @exp2(pitch), tone(&out), 0.0005);
    };
}
test "a tube lights with every so many pushes, and drifts away without them" {
    var out: [24000]f32 = undefined;
    for ([_][]const u8{ "tubes(pitch, 1)", "tubes(pitch, 5)", "tubes(pitch, 24)", "tubes(pitch, 5, 0)" }, [_]f32{ 1, 5, 24, 5 * 1.03 }) |word, by| {
        var buf: [100]u8 = undefined;
        const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nout = {s}", .{word}));
        defer r.destroy();
        try play(r, &.{ 2, 1, 0, 0 }, &out, 64);
        // The first one still finds its place.
        try testing.expectApproxEqRel(261.625565 * 4 / by, tone(out[4000..]), 0.002);
    }
}
test "the circuits among the blocks let lows through, take highs away, and stay in bounds" {
    var out: [12000]f32 = undefined;
    for ([_][]const u8{ "howl", "logic", "bridge" }) |word| {
        errdefer std.debug.print("{s}\n", .{word});
        var level: [3]f32 = undefined;
        for ([_][]const u8{ "sine(-1) * 0.1, 1000, 0.3", "sine(4) * 0.1, 1000, 0.3", "saw(-1) * 6, 1000, 1" }, &level) |args, *to| {
            var buf: [100]u8 = undefined;
            const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nout = {s}({s})", .{ word, args }));
            defer r.destroy();
            try play(r, &.{ 0, 1, 0, 0 }, &out, 64);
            to.* = loudness(out[4000..]);
            var other: [12000]f32 = undefined;
            const again = try make(try std.fmt.bufPrint(&buf, "protein osc X\nout = {s}({s})", .{ word, args }));
            defer again.destroy();
            try play(again, &.{ 0, 1, 0, 0 }, &other, 1);
            try testing.expectEqualSlices(f32, &out, &other);
        }
        errdefer std.debug.print("{any}\n", .{level});
        try testing.expect(level[0] > 0.04 and level[0] < 0.14);
        try testing.expect(level[1] < level[0] / 8);
        try testing.expect(level[2] > 0.2 and level[2] < 4);
    }
}
test "frame by frame or in blocks, the result is the same" {
    const text = "protein effect X\nknob t 1 to 90 at 7.3\nsum = low(in, 900, 0.8) + prev(tail) * 0.7\nw = env(in, 3, 40, 0.4, 30) * lfo(3) + follow(in, 20)\ntail = diffuse(delay(sum, t), 5) + comb(w, 11) * 0.2 + last\nout = tanh(tail) + ladder(sum, 2000, 0.9)\n";
    var fixed: [512]u8 = undefined;
    const size = std.mem.replacementSize(u8, text, " + last", "");
    _ = std.mem.replace(u8, text, " + last", "", &fixed);
    var all: [3][5000]f32 = undefined;
    for ([_]usize{ 64, 1, 17 }, &all) |n, *out| {
        const r = try make(fixed[0..size]);
        defer r.destroy();
        try play(r, &.{ 0.9, 0, 0 }, out, n);
    }
    for (all[0], all[1], all[2]) |a, b, c| {
        try testing.expectEqual(a, b);
        try testing.expectEqual(a, c);
    }
    try testing.expect(loudness(&all[0]) > 0.01);
}
test "filters let through what they should" {
    var out: [24000]f32 = undefined;
    const Case = struct { []const u8, f32, f32 };
    // An octave is 6 dB for each pole, and there are always two octaves between.
    for ([_]Case{ .{ "low(x, 250)", 0.1, 0.8 }, .{ "low1(x, 250)", 0.3, 0.8 }, .{ "ladder(x, 250, 0) * 1", 0.02, 0.6 }, .{ "high(x, 4000)", 0.1, 0.8 }, .{ "high1(x, 4000)", 0.3, 0.8 } }) |c| {
        const up = std.mem.startsWith(u8, c[0], "high");
        for ([_]f32{ -3, 2 }) |pitch| {
            var buf: [100]u8 = undefined;
            const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nx = sine(pitch)\nout = {s}", .{c[0]}));
            defer r.destroy();
            // Two more octaves for the highpass.
            const at = if (up and pitch > 0) pitch + 3 else pitch;
            try play(r, &.{ at, 1, 0, 0 }, &out, 64);
            const v = loudness(out[12000..]) * @sqrt(2.0);
            errdefer std.debug.print("{s} at {d}: {d}\n", .{ c[0], at, v });
            if ((pitch < 0) == up) try testing.expect(v < c[1]) else try testing.expect(v > c[2] and v < 1.05);
        }
    }
}
test "a delay is as late as it says, and prev is one frame" {
    const r = try make("protein effect X\nhit = in - prev(in)\nlate = delay(hit, 10)\nout = late + prev(hit) * 0.5");
    defer r.destroy();
    @memset(r.input(0), both(1));
    var at: usize = 0;
    while (at < 1024) : (at += 64) {
        try testing.expect(r.go(0, &.{}, 0, 64));
        for (r.output(), at..) |x, i| try testing.expectApproxEqAbs(@as(f32, if (i == 1) 0.5 else if (i == 480) 1 else 0), x[0], 0.001);
    }
}
/// How much of a sound is at one frequency.
fn at_(out: []const f32, hz: f32) f32 {
    var c: f64 = 0;
    var s: f64 = 0;
    for (out, 0..) |x, i| {
        const w = @as(f64, @floatFromInt(i)) * hz / rate * std.math.tau;
        // Nothing begins or ends all at once.
        const window = 1 - @cos(@as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(out.len)) * std.math.tau);
        c += x * window * @cos(w);
        s += x * window * @sin(w);
    }
    return @floatCast(2 * @sqrt(c * c + s * s) / @as(f64, @floatFromInt(out.len)));
}
test "tones move by hertz with one block, and by semitones with another" {
    var out: [48000]f32 = undefined;
    for ([_]f32{ 30, -45 }) |hz| for ([_]f32{ 100, 1000, 6000 }) |tone_| {
        var buf: [120]u8 = undefined;
        const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nout = shift(sine(octaves({d} / 261.625565)), {d})", .{ tone_, hz }));
        defer r.destroy();
        try play(r, &.{ 0, 1, 0, 0 }, &out, 64);
        errdefer std.debug.print("{d} by {d}: {d} {d} {d}\n", .{ tone_, hz, at_(out[9600..], tone_ + hz), at_(out[9600..], tone_ - hz), at_(out[9600..], tone_) });
        try testing.expectApproxEqAbs(1, at_(out[9600..], tone_ + hz), 0.03);
        try testing.expect(at_(out[9600..], tone_ - hz) < 0.01 and at_(out[9600..], tone_) < 0.01);
    };
    for ([_]f32{ 12, -12, 7 }) |semitones| {
        var buf: [120]u8 = undefined;
        // A grain that a whole number of waves fits into, so that they meet.
        const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nout = tune(sine(octaves(400 / 261.625565)), {d}, 50)", .{semitones}));
        defer r.destroy();
        try play(r, &.{ 0, 1, 0, 0 }, &out, 64);
        try testing.expectApproxEqRel(400 * @exp2(semitones / 12), tone(out[9600..]), 0.01);
    }
}
test "a synced saw has the pitch of its base, and hardly any tones between" {
    var out: [48000]f32 = undefined;
    const r = try make("protein osc X\nout = sync(octaves(2310 / 261.625565), octaves(1000 / 261.625565))");
    defer r.destroy();
    try play(r, &.{ 0, 1, 0, 0 }, &out, 64);
    try testing.expect(at_(&out, 2000) > 0.3);
    // Where its overtones would be folded to if its jumps were hard.
    var most: f32 = 0;
    for ([_]f32{ 500, 1500, 2310, 2500, 3500 }) |hz| most = @max(most, at_(&out, hz));
    try testing.expect(most < 0.002);
    // At its own pitch it is a plain saw.
    const a = try make("protein osc X\nout = sync(pitch, pitch - 9) - prev(plain)\nplain = saw(pitch)");
    defer a.destroy();
    try play(a, &.{ 0, 1, 0, 0 }, out[0..20000], 64);
    try testing.expect(loudness(out[4..20000]) < 0.2);
}
test "what is struck rings for as long as it should, and is as loud" {
    var out: [48000]f32 = undefined;
    for ([_]f32{ 100, 440, 3000 }) |hz| for ([_]f32{ 200, 800 }) |ms| {
        var buf: [160]u8 = undefined;
        const r = try make(try std.fmt.bufPrint(&buf, "protein osc X\nhit = gate - prev(hit2)\nhit2 = gate * 1\nout = ring(hit, {d}, {d})", .{ hz, ms }));
        defer r.destroy();
        try play(r, &.{ 0, 1, 0, 0 }, &out, 64);
        const n: usize = @intFromFloat(ms * 48);
        const first = loudness(out[0..960]);
        const last = loudness(out[n..][0..960]);
        errdefer std.debug.print("{d} Hz {d} ms: {d} {d}\n", .{ hz, ms, first, last });
        try testing.expect(last < first * 0.0015 and last > first * 0.0005);
        try testing.expectApproxEqRel(hz, tone(out[0 .. n / 2]), 0.01);
    };
}
test "a low-pass gate gets darker as it gets quieter" {
    var out: [24000]f32 = undefined;
    const r = try make("protein osc X\nhit = decay(gate, 40)\nlow_ = sine(-1)\nhigh_ = sine(4.5)\nout = lowgate(low_ + high_, hit * 8, 200)");
    defer r.destroy();
    try play(r, &.{ 0, 1, 0, 0 }, &out, 64);
    const low = 261.625565 / 2.0;
    const high = 261.625565 * 22.627417;
    const early = out[200..3000];
    const late = out[9000..16000];
    errdefer std.debug.print("early {d} {d} late {d} {d}\n", .{ at_(early, low), at_(early, high), at_(late, low), at_(late, high) });
    try testing.expect(at_(early, high) > 0.05 and at_(early, low) > 0.1);
    // Of the low tone more is left than of the high one.
    try testing.expect(at_(late, low) / at_(early, low) > 5 * at_(late, high) / at_(early, high));
    try testing.expect(loudness(out[22000..]) < 0.01);
}
/// The value while each of so many gates is open.
fn gates(comptime word: []const u8, n: comptime_int) ![n]f32 {
    const r = try make("protein control X\nout = " ++ word);
    defer r.destroy();
    var out: [n]f32 = undefined;
    for (&out) |*y| for ([_]f32{ 1, 0 }) |open| {
        @memset(r.input(0), both(open));
        try testing.expect(r.go(0, &.{}, 0, 64));
        if (open == 1) y.* = r.output()[63][0];
    };
    return out;
}
test "gates become rhythms and riffs" {
    try testing.expectEqual([8]f32{ 1, 0, 0, 1, 0, 0, 1, 0 }, try gates("euclid(gate, 3, 8)", 8));
    try testing.expectEqual([8]f32{ 0, 0, 1, 0, 0, 1, 0, 1 }, try gates("euclid(gate, 3, 8, 1)", 8));
    try testing.expectEqual([8]f32{ 1, 1, 1, 1, 1, 1, 1, 1 }, try gates("euclid(gate, 9, 4)", 8));
    try testing.expectEqual([4]f32{ 0, 0, 0, 0 }, try gates("euclid(gate, 0, 4)", 4));
    // Digits as they are written, over and over.
    const steps = try gates("steps(gate, 1000, 0020, 1, 2222)", 20);
    try testing.expectEqualSlices(f32, &.{ 0.7, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0.7, 1, 1, 1, 1, 0.7, 0, 0, 0 }, &steps);
    const same = try gates("riff(gate, 16)", 48);
    try testing.expectEqualSlices(f32, same[0..16], same[16..32]);
    try testing.expectEqualSlices(f32, same[0..16], same[32..48]);
    for (same[0..15], same[1..16]) |a, b| try testing.expect(a != b);
    const other = try gates("riff(gate, 4, 1)", 8);
    try testing.expect(other[0] != other[4] and other[1] != other[5]);
}
test "slopes take their time, and drift and chaos stay where they should" {
    var out: [48000]f32 = undefined;
    const r = try make("protein control X\nout = slope(gate, 100, 400)");
    defer r.destroy();
    try play(r, &.{ 1, 0, 0, 0 }, &out, 64);
    try testing.expectApproxEqAbs(0.5, out[2400], 0.01);
    try testing.expectApproxEqAbs(1, out[4800], 0.01);
    try testing.expectApproxEqAbs(0.5, out[4800 + 9600], 0.01);
    try testing.expectEqual(0, out[30000]);
    // Over and over, without any gate, up to where it can be heard.
    const a = try make("protein control X\nout = slope(0, 1, 1, 1) - 0.5");
    defer a.destroy();
    try play(a, &.{ 0, 0, 0, 0 }, &out, 64);
    try testing.expectApproxEqRel(490, tone(&out), 0.03);
    for ([_][]const u8{ "drift(5)", "chaos(5)", "right(chaos(300))" }) |word| {
        var buf: [80]u8 = undefined;
        const c = try make(try std.fmt.bufPrint(&buf, "protein control X\nout = {s}", .{word}));
        defer c.destroy();
        try play(c, &.{ 0, 0, 0, 0 }, &out, 64);
        const low, const high = std.mem.minMax(f32, &out);
        errdefer std.debug.print("{s} from {d} to {d}\n", .{ word, low, high });
        try testing.expect(low >= -1 and high <= 1 and high - low > 0.7);
        for (out[0..47999], out[1..]) |x, y| try testing.expect(@abs(x - y) < 0.35);
    }
}
test "a line may be called what a block is called" {
    const r = try make("protein effect X\nring = in * 0.5\nout = ring(ring, 400) + ring");
    r.destroy();
}
test "whatever breaks is found, and does not stop anything" {
    const r = try make("protein effect X\nfine = in * 0.5\ngrows = in + prev(grows) * 1.5\nout = fine + grows");
    defer r.destroy();
    @memset(r.input(0), both(1));
    var n: usize = 0;
    while (r.go(0, &.{}, 0, 64)) n += 1;
    try testing.expect(n > 1 and n < 10);
    try testing.expectEqual(1, r.culprit(64).?);
    const t = try Trial.hold(testing.allocator, "protein effect X\nknob back 0 to 1.2 at 0.5\nfine = in * 0.5\ngrows = in + prev(grows) * back\nout = fine + grows * 0.2", rate, null);
    try testing.expectEqual(Trial.Finding.broken, t.finding);
    try testing.expectEqual(Trial.Turned.highest, t.knobs);
    try testing.expectEqual(1, t.box.?);
    // Too loud is held back, and somebody who hears nothing is told.
    try testing.expectEqual(Trial.Finding.loud, (try Trial.hold(testing.allocator, "protein effect X\nout = in * 100", rate, null)).finding);
    try testing.expectEqual(Trial.Finding.silent, (try Trial.hold(testing.allocator, "protein effect X\nout = side * 0", rate, null)).finding);
    try testing.expectEqual(Trial.Finding.lopsided, (try Trial.hold(testing.allocator, "protein effect X\nout = in * 0.1 + 0.5", rate, null)).finding);
}
test "another version goes on where the last one was" {
    const old = try make("protein osc X\ntone = saw(pitch)\nout = delay(tone, 50)");
    defer old.destroy();
    var out: [4096]f32 = undefined;
    try play(old, &.{ 0, 1, 0, 0 }, &out, 64);
    const new = try make("protein osc X\nother = sine(pitch)\ntone = saw(pitch)\nout = delay(tone, 50) + other * 0");
    defer new.destroy();
    new.inherit(old);
    const before = out[out.len - 1];
    var after: [64]f32 = undefined;
    try play(new, &.{ 0, 1, 0, 0 }, &after, 64);
    // A saw at middle C moves by about a hundredth per frame, but for its jump.
    try testing.expect(@abs(after[0] - before) < 0.05 or @abs(after[0] - before) > 1.5);
    try testing.expect(loudness(&after) > 0.1);
}
test "whatever somebody types, nothing falls over" {
    var random = std.Random.DefaultPrng.init(3);
    const x = random.random();
    const words = [_][]const u8{ "a", "b", "c", "out", "in", "gate", "pitch", "cut", "=", "+", "-", "*", "/", "(", ")", ",", "<", ">", "0", "1", "0.5", "1e9", "99999999", "-3", "prev(", "prev(a)", "prev(out)", "low(", "delay(", "ladder(", "saw(", "noise()", "env(", "swarm(", "comb(", "pick(", "count(", "thin(", "crush(", "\n", "\n", "\n", "a = ", "b = ", "c = ", "out = ", "knob k 0 to 1 at 0.5", "---", "#", "$", "ä" };
    var good: usize = 0;
    for (0..6000) |_| {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(testing.allocator);
        try text.appendSlice(testing.allocator, "protein ");
        try text.appendSlice(testing.allocator, @tagName(x.enumValue(blocks.Sort)));
        try text.appendSlice(testing.allocator, " X\n");
        for (0..x.uintLessThan(usize, 24)) |_| {
            try text.appendSlice(testing.allocator, words[x.uintLessThan(usize, words.len)]);
            if (x.boolean()) try text.append(testing.allocator, ' ');
        }
        try wild(text.items, x, &good);
    }
    // Lines that are right in themselves, with names and numbers from anywhere.
    const ops = std.enums.values(blocks.Op);
    for (0..1500) |_| {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(testing.allocator);
        const sort = x.enumValue(blocks.Sort);
        try text.print(testing.allocator, "protein {t} X\nknob k -10 to 10000 at 3\n", .{sort});
        const n = 1 + x.uintLessThan(usize, 12);
        for (0..n) |i| {
            const op = while (true) {
                const o = ops[x.uintLessThan(usize, ops.len)];
                if (blocks.suits(o, sort)) break o;
            };
            if (i + 1 == n) try text.appendSlice(testing.allocator, "out = ") else try text.print(testing.allocator, "l{d} = ", .{i});
            try text.print(testing.allocator, "{t}(", .{op});
            for (blocks.of(op).?.args, 0..) |_, k| {
                if (k > 0) try text.appendSlice(testing.allocator, ", ");
                switch (x.uintLessThan(u8, 5)) {
                    0 => try text.appendSlice(testing.allocator, "k"),
                    1 => try text.appendSlice(testing.allocator, sort.inputs()[x.uintLessThan(usize, sort.inputs().len)]),
                    2 => if (i > 0) try text.print(testing.allocator, "l{d}", .{x.uintLessThan(usize, i)}) else try text.appendSlice(testing.allocator, "1"),
                    3 => try text.appendSlice(testing.allocator, "prev(out)"),
                    else => try text.print(testing.allocator, "{d}", .{([_]f32{ -1000, -1, 0, 0.5, 1, 40, 3000 })[x.uintLessThan(usize, 7)]}),
                }
            }
            try text.appendSlice(testing.allocator, ")\n");
        }
        try wild(text.items, x, &good);
    }
    try testing.expect(good > 1400);
}
/// If it is a program, it runs, with nonsense at every jack.
fn wild(text: []const u8, x: std.Random, good: *usize) !void {
    var f = Program.Fault{};
    errdefer std.debug.print("{s}\n", .{text});
    const p = Program.compile(testing.allocator, text, &f) catch |e| {
        try testing.expect(e == error.Fault and f.len > 0);
        return;
    };
    good.* += 1;
    const r = try Run.create(testing.allocator, p, rate, 5);
    defer r.destroy();
    const wildest = [_]f32{ 0, 1, -1, 1e30, -1e30, std.math.inf(f32), std.math.nan(f32), 0.5 };
    for (0..6) |_| {
        var knobs: [Program.most_knobs]f32 = undefined;
        for (&knobs) |*k| k.* = wildest[x.uintLessThan(usize, wildest.len)];
        r.turn(&knobs, 64);
        for (0..r.program.sort.inputs().len) |i| for (r.input(i)) |*v| {
            v.* = .{ wildest[x.uintLessThan(usize, wildest.len)], x.float(f32) };
        };
        for (0..r.voices) |v| if (r.go(v, &.{ .playing = true, .beats = 1e9, .each = 0.1 }, 0, 64)) {
            for (r.output()) |y| try testing.expect(@reduce(.And, @abs(y) <= both(Run.ceiling)));
        } else {
            _ = r.culprit(64);
        };
        r.listen(64);
    }
}

test "RC bench export matches both channels of the loaded network across block boundaries" {
    const analog = @import("analog");
    const net = analog.network;
    const board = analog.Board.example();
    var list: [net.max_parts]net.Part = undefined;
    const bridge = [_]net.Part{
        .{ .kind = .capacitor, .a = 1, .b = 9, .value = 100e-9 },
        .{ .kind = .resistor, .a = 9, .b = 0, .value = 68000 },
        .{ .kind = .resistor, .a = 9, .b = 3, .value = 4700 },
        .{ .kind = .capacitor, .a = 3, .b = 0, .value = 33e-9 },
        .{ .kind = .resistor, .a = 3, .b = 2, .value = 1000 },
        .{ .kind = .resistor, .a = 2, .b = 0, .value = 10000 },
        .{ .kind = .capacitor, .a = 2, .b = 9, .value = 18e-9 },
    };
    // A ladder with all eight internal nodes and all sixteen parts.
    var ladder: [net.max_parts]net.Part = undefined;
    for (0..8) |i| {
        const node: u8 = @intCast(net.node_count - i - 1);
        ladder[2 * i] = .{ .kind = .resistor, .a = if (i == 0) 1 else node + 1, .b = node, .value = 1000 };
        ladder[2 * i + 1] = .{ .kind = .capacitor, .a = node, .b = 0, .value = 100e-9 };
    }
    for ([_][]const net.Part{ board.netlist(&list), &bridge, &ladder }) |parts| {
        for ([_]f32{ 32000, 44100, 48000, 96000 }) |fs| {
            var buf: [4096]u8 = undefined;
            const text = try analog.transfer.protein(&buf, parts, fs);
            var fault: Program.Fault = .{};
            const program = try Program.compile(testing.allocator, text, &fault);
            const r = try Run.create(testing.allocator, program, fs, 1);
            defer r.destroy();
            const circuit = try net.compile(parts, fs);
            var refs = [_]net.Network{ circuit, circuit };
            const knobs: [Program.most_knobs]f32 = @splat(0);
            var at: usize = 0;
            var expected: [Run.block][2]f64 = undefined;
            for (0..200) |block| {
                const n = 1 + (block * 17) % Run.block;
                r.turn(&knobs, n);
                for (program.sort.inputs(), 0..) |_, i| @memset(r.input(i), both(0));
                for (r.input(0)[0..n], 0..) |*sample, i| {
                    sample.* = .{
                        if (at == 0) 1 else if (at < 100) 0 else if (at < 4000) 0.75 else -0.3,
                        @sin(0.2 * @as(f32, @floatFromInt(at))),
                    };
                    inline for (0..2) |ch| expected[i][ch] = refs[ch].tick(sample.*[ch]);
                    at += 1;
                }
                try testing.expect(r.go(0, &.{}, 0, n));
                for (r.output()[0..n], expected[0..n]) |sample, want| {
                    inline for (0..2) |ch| try testing.expectApproxEqAbs(want[ch], @as(f64, sample[ch]), 0.0002);
                }
            }
        }
    }
}
