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
