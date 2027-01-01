//! Moog's circuits in the rack: what each new module does, and what stays as it
//! was.
const std = @import("std");
const sig = @import("../../signal.zig");
const Module = @import("../../module.zig");
const Vesta = @import("circuits.zig");
const Bench = @import("../../vintage_tests.zig").Bench;
const energy = @import("../../vintage_tests.zig").energy;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const expect = std.testing.expect;
const rate = 48000;

/// A sine at a jack, for the block with this number.
fn sing(b: Bench, jack: usize, voice: usize, hz: f64, n: usize, loud: f64) void {
    for (&b.hand.in.values[jack][voice], 0..) |*x, i| {
        const t = @as(f64, @floatFromInt(n * sig.block + i)) / rate;
        x.* = sig.both(@floatCast(loud * @sin(std.math.tau * @mod(hz * t, 1))));
    }
}
/// How much of a tone gets through, in decibels.
fn through(b: Bench, in: usize, hz: f64) f32 {
    var got: f32 = 0;
    var gave: f32 = 0;
    for (0..260) |n| {
        sing(b, in, 0, hz, n, 0.02);
        b.run(1);
        if (n < 160) continue;
        got += energy(b.audio(0));
        gave += energy(&b.hand.in.values[in][0]);
    }
    return 10 * std.math.log10(got / gave);
}

test "the 904 is a low pass, a high pass, a band or a gap, and WIDTH says how far apart its two halves are" {
    const b = try Bench.init(.vesta1_vcf);
    defer b.deinit();
    const in = b.plug("In", 1);
    const cutoff = b.plug("Cutoff", 1);
    const width = b.plug("Width", 1);
    b.set("RESO", 0);
    b.set("AGE", 0);
    b.set("CUTOFF", 1000);
    // Three octaves below, in the middle, and three above.
    const hz = [_]f64{ 125, 1000, 8000 };
    var left: [4][3]f32 = undefined;
    for (&left, 0..) |*to, mode| {
        b.set("MODE", @intCast(mode));
        b.set("WIDTH", 30);
        for (to, hz) |*x, f| x.* = through(b, in, f);
    }
    errdefer std.debug.print("{any}\n", .{left});
    for (left, [4][3]f32{ .{ 0, -12, -72 }, .{ -72, -12, 0 }, .{ -36, 0, -36 }, .{ -2, -46, -2 } }) |got, want| for (got, want) |x, y| {
        try near(y, x, @as(f32, if (y < -20) 5 else 1.5));
    };
    // Closer together, less is left of what is beside a band, and nothing is lost
    // of the band itself.
    b.set("MODE", 2);
    b.set("WIDTH", 0);
    const narrow = [2]f32{ through(b, in, 125), through(b, in, 1000) };
    try expect(narrow[0] < left[2][0] - 8);
    try near(0, narrow[1], 0.7);
    // The jack does what the knob does: 50 percent of eight octaves.
    b.hand.hold(width, 0, 0.75);
    try near(left[2][0], through(b, in, 125), 0.5);
    // And the cutoff moves both halves.
    b.set("CV AMT", 100);
    b.hand.hold(cutoff, 0, 0.375);
    b.hand.hold(width, 0, 0);
    try near(0, through(b, in, 8000), 1);
}
test "the 904 whistles as a low pass and as a high pass, and only its low half does in between" {
    for ([_]i32{ 0, 1, 2, 3 }) |mode| {
        const b = try Bench.init(.vesta1_vcf);
        defer b.deinit();
        const in = b.plug("In", 1);
        b.set("MODE", mode);
        b.set("AGE", 0);
        b.set("RESO", 100);
        b.set("CUTOFF", 1000);
        b.set("WIDTH", 20);
        for (0..1200) |n| {
            b.hand.hold(in, 0, if (n == 0) 0.5 else 0);
            b.run(1);
        }
        // Count how often it goes up through nothing.
        var climbs: f32 = 0;
        var last: f32 = 0;
        for (0..750) |_| {
            b.run(1);
            for (b.audio(0)) |x| {
                climbs += @floatFromInt(@intFromBool(last <= 0 and x[0] > 0));
                last = x[0];
            }
        }
        errdefer std.debug.print("mode {d}: {d} Hz\n", .{ mode, climbs });
        // The band's upper edge lies an octave up, and the gap's lower one an
        // octave down.
        const want = ([_]f32{ 1000, 1000, 2000, 500 })[@intCast(mode)];
        try near(want, climbs, want * 0.02);
    }
}
test "a filter that comes back into play brings no old sound along" {
    const b = try Bench.init(.vesta1_vcf);
    defer b.deinit();
    const in = b.plug("In", 1);
    b.set("MODE", 2);
    b.set("RESO", 100);
    b.set("CUTOFF", 80);
    for (0..100) |n| {
        sing(b, in, 0, 80, n, 1);
        b.run(1);
    }
    b.set("MODE", 1);
    b.set("RESO", 0);
    b.hand.hold(in, 0, 0);
    for (0..400) |_| b.run(1);
    b.set("MODE", 2);
    for (0..50) |_| {
        b.run(1);
        try expect(energy(b.audio(0)) < 1e-12);
    }
}
test "the ladder as it was, with the outputs and the bass that it got later" {
    const b = try Bench.init(.ladder);
    defer b.deinit();
    const in = b.plug("In", 1);
    // Two octaves above the cutoff each rung takes 12.3 dB.
    b.set("RESO", 0);
    b.set("CUTOFF", 500);
    for ([_]f32{ 4, 3, 2, 1 }, 0..) |rungs, mode| {
        b.set("MODE", @intCast(mode));
        try near(-12.3 * rungs, through(b, in, 2000), 0.5);
    }
    // At the top, resonance leaves a fifth of the bass, or all of it.
    b.set("MODE", 0);
    b.set("CUTOFF", 2000);
    b.set("RESO", 80);
    const thin = through(b, in, 60);
    b.set("BASS", 100);
    const full = through(b, in, 60);
    errdefer std.debug.print("{d} and {d}\n", .{ thin, full });
    try near(20 * std.math.log10(1.0 / (1 + 0.8 * 4.4)), thin, 0.3);
    try near(0, full, 0.3);
}

/// One second of an oscillator, from its first jack or another one.
fn listen(b: Bench, jack: usize, to: []f32) void {
    var n: usize = 0;
    while (n + 64 <= to.len) : (n += 64) {
        b.run(1);
        for (b.m.out[jack].audio.data[0], to[n..][0..64]) |x, *y| y.* = x[0];
    }
}
test "each wave of the Model D is the one that its panel shows" {
    const x = try alloc.create([9600]f32);
    defer alloc.destroy(x);
    for (Vesta.waves, 0..) |wave, i| {
        const b = try Bench.init(.model_d);
        defer b.deinit();
        b.set("AGE", 0);
        b.set("OCTAVE", -3);
        b.set("WAVE", @intCast(i));
        listen(b, 0, x);
        listen(b, 0, x);
        errdefer std.debug.print("{s}\n", .{wave.name});
        var most: f32 = -9;
        var least: f32 = 9;
        var mean: f32 = 0;
        var high: f32 = 0;
        var rises: f32 = 0;
        // Six whole cycles.
        const n = 8806;
        for (x[0..n], x[1 .. n + 1]) |p, q| {
            most = @max(most, q);
            least = @min(least, q);
            mean += q / n;
            high += @as(f32, if (q > 0) 1 else 0) / n;
            rises += @as(f32, if (q > p) 1 else 0) / n;
        }
        // None of them has a voltage that stays.
        try near(0, mean, 0.02);
        const swing = most - least;
        switch (i) {
            0 => try near(1.7, swing, 0.03),
            1 => try near(1.58, swing, 0.04),
            2, 3 => try expect(swing > 1.98 and (rises > 0.9) == (i == 2)),
            else => {
                try expect(swing > 1.74);
                try near(wave.width, high, 0.01);
            },
        }
        // The jack beside it always has the saw, for setting back another one.
        listen(b, 1, x);
        try expect(std.mem.max(f32, x) > 0.95 and std.mem.min(f32, x) < -0.95);
    }
}
test "Moog's oscillators go down as far as a slow vibrato" {
    for ([_]Module.Kind{ .model_d, .vesta1_vco }) |kind| {
        const b = try Bench.init(kind);
        defer b.deinit();
        b.set("AGE", 0);
        b.set("OCTAVE", -6);
        // Middle C over 64 is 4.088 Hz.
        var climbs: f32 = 0;
        var last: f32 = 0;
        for (0..3750) |_| {
            b.run(1);
            for (b.audio(0)) |x| {
                climbs += @floatFromInt(@intFromBool(last <= 0 and x[0] > 0));
                last = x[0];
            }
        }
        try near(20.4, climbs, 1);
    }
}
test "at the jack Start, every note begins the 921 at the same place" {
    const x = try alloc.create([2][6400]f32);
    defer alloc.destroy(x);
    for ([_]i32{ 0, 50 }) |at| for ([_]i32{ 1, 2 }) |sync| {
        for (x, 0..) |*to, run| {
            const b = try Bench.init(.vesta1_vco);
            defer b.deinit();
            b.set("AGE", 0);
            b.set("SAW", 100);
            b.set("SINE", 0);
            b.set("START AT", at);
            b.set("SYNC", sync);
            const jack = b.plug("Start", 1);
            // Two that have run for different times.
            for (0..37 + 11 * run) |_| b.run(1);
            b.hand.hold(jack, 0, 1);
            listen(b, 0, to);
        }
        for (x[0][64..], x[1][64..]) |p, q| try near(p, q, 1e-4);
        // Without high tones, a saw swings around the place where it begins.
        var mean: f32 = 0;
        for (x[0][18..50]) |p| mean += p / 32;
        try near(@as(f32, if (at == 0) -1 else 0) + 34.0 / 183.5, mean, 0.03);
    };
}
test "the outputs of the 921 are its waves, and its first one the mix of them" {
    const b = try Bench.init(.vesta1_vco);
    defer b.deinit();
    for ([_][]const u8{ "SINE", "TRIANGLE", "SAW", "PULSE" }, [_]i32{ 10, 20, 30, 40 }) |name, v| b.set(name, v);
    for (0..40) |_| b.run(1);
    for (0..64) |i| {
        var sum: f32 = 0;
        for (1..5, [_]f32{ 0.1, 0.2, 0.3, 0.4 }) |jack, part| sum += part * b.m.out[jack].audio.data[0][i][0];
        try near(sum, b.audio(0)[i][0], 1e-5);
    }
}
test "the 911 waits, goes around, and listens to its jacks" {
    const b = try Bench.init(.vesta1_env);
    defer b.deinit();
    const gate = b.plug("Gate", 8);
    for ([_]struct { []const u8, i32 }{ .{ "DELAY", 20 }, .{ "ATTACK", 10 }, .{ "HOLD", 1 }, .{ "DECAY", 40 }, .{ "SUSTAIN", 0 }, .{ "AGE", 0 }, .{ "VELO", 100 } }) |x| b.set(x[0], x[1]);
    const velo = b.plug("Velo", 8);
    const time = b.plug("Time", 8);
    for (0..8) |v| b.hand.hold(velo, v, if (v == 1) 0.5 else 1);
    // Half of an octave for each tenth: the third voice takes twice the time.
    b.hand.hold(time, 2, 0.5);
    b.run(8);
    for (0..8) |v| b.hand.hold(gate, v, if (v == 7) 0 else 1);
    const Run = struct {
        /// The highest point of each voice, and when that was.
        fn f(x: Bench, blocks: usize) [8][2]f32 {
            var top: [8][2]f32 = @splat(.{ 0, 0 });
            for (0..blocks) |n| {
                x.run(8);
                for (&top, 0..) |*t, v| for (x.m.out[0].cv.data[v], 0..) |y, i| if (y > t[0]) {
                    t.* = .{ y, @as(f32, @floatFromInt(n * 64 + i + 1)) / 48 };
                };
            }
            return top;
        }
    }.f;
    var top = Run(b, 60);
    errdefer std.debug.print("{any}\n", .{top});
    for (0..3, [_]f32{ 1, 0.5, 1 }, [_]f32{ 30, 30, 60 }) |v, high, ms| {
        try near(high, top[v][0], 1e-3);
        try near(ms, top[v][1], 0.2);
    }
    try equal(0, top[7][0]);
    // Long after that, it is over, unless it loops.
    for (0..400) |_| b.run(8);
    top = Run(b, 100);
    try expect(top[0][0] < 0.001);
    b.set("LOOP", 1);
    top = Run(b, 100);
    try expect(top[0][0] > 0.999 and top[7][0] == 0);
    // Always means without a key.
    b.set("LOOP", 2);
    top = Run(b, 100);
    try expect(top[7][0] > 0.999);
}
