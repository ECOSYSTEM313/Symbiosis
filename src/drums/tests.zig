const std = @import("std");
const drums = @import("root.zig");
const Synth = drums.Synth;
const testing = std.testing;
const alloc = testing.allocator;
const expect = testing.expect;

/// Sets every control to a number from the reference, which has them in order.
fn configure(s: anytype, words: anytype) !void {
    var p = s.parameters;
    inline for (@TypeOf(s.*).controls) |c| {
        const word = words.next().?;
        const field = &@field(p, c.field);
        if (@typeInfo(@TypeOf(field.*)) == .@"enum") {
            field.* = @fromBackingInt(try std.fmt.parseInt(i32, word, 10));
        } else if (c.index) |k| {
            field[k] = try std.fmt.parseFloat(f32, word);
        } else if (@TypeOf(field.*) == i32) {
            field.* = try std.fmt.parseInt(i32, word, 10);
        } else field.* = try std.fmt.parseFloat(f32, word);
    }
    s.setParameters(p);
}
test "the drum synths sound like the originals" {
    const notes = [_]i32{ 36, 38, 42, 47, 49, 52, 55, 39, 46, 60 };
    var lines = std.mem.tokenizeScalar(u8, @embedFile("reference"), '\n');
    var turn: usize = 0;
    var bad = false;
    while (lines.next()) |line| : (turn += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const kind = std.meta.stringToEnum(drums.Kind, words.next().?).?;
        const synth = try Synth.create(alloc, kind, try std.fmt.parseFloat(f64, words.next().?));
        defer synth.destroy(alloc);
        switch (synth) {
            inline else => |s| try configure(s, &words),
        }
        try testing.expectEqualStrings("|", words.next().?);
        const stereo = switch (kind) {
            .monster_clap, .butterfly_snare, .butterfly_fm, .water_temple, .stone_temple => true,
            else => false,
        };
        var worst: f64 = 0;
        var at: usize = 0;
        for (0..20000) |frame| {
            const hit: ?struct { f64, usize } = switch (frame) {
                0 => .{ 1, 0 },
                3000 => .{ 0.5, 1 },
                3100 => .{ 0.75, 2 },
                14000 => .{ 0.25, 3 },
                else => null,
            };
            if (hit) |h| {
                const note = notes[turn % 7 + h[1]];
                synth.trigger(h[0], note, @rem(note, 2) == 0);
            }
            if (frame == 9000) switch (synth) {
                .monster_hat => |s| s.closeFoot(),
                else => synth.release(),
            };
            const x = synth.next();
            if (frame % 397 != 5) continue;
            for (x[0..if (stereo) 2 else 1]) |y| {
                const off = @abs(y - try std.fmt.parseFloat(f64, words.next().?));
                if (!(off <= worst)) {
                    worst = off;
                    at = frame;
                }
            }
        }
        try testing.expectEqual(null, words.next());
        if (!(worst < 2e-6)) {
            bad = true;
            std.debug.print("{t} {d}: off by {e} at {d}\n", .{ kind, turn % 7, worst, at });
        }
    }
    // All that were ported, but for the two that have files of their own.
    try testing.expectEqual(13 * 7, turn);
    try testing.expect(!bad);
}

test "Butterfly Nest sounds like the original" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("nest"), '\n');
    var turn: usize = 0;
    var bad = false;
    while (lines.next()) |line| : (turn += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const synth = try Synth.create(alloc, .butterfly_nest, try std.fmt.parseFloat(f64, words.next().?));
        defer synth.destroy(alloc);
        const s = synth.butterfly_nest;
        try configure(s, &words);
        try testing.expectEqualStrings("|", words.next().?);
        var worst: f64 = 0;
        var loudest: f64 = 0;
        var at: usize = 0;
        for (0..20000) |frame| {
            switch (frame) {
                0 => s.trigger(1),
                3000 => s.trigger(0.5),
                3100 => s.trigger(0.75),
                14000 => s.trigger(0.25),
                else => {},
            }
            const x = synth.next();
            if (frame % 397 != 5) continue;
            for (x[0..if (s.parameters.model == .physical) 2 else 1]) |y| {
                const right = try std.fmt.parseFloat(f64, words.next().?);
                loudest = @max(loudest, @abs(right));
                const off = @abs(y - right);
                if (!(off <= worst)) {
                    worst = off;
                    at = frame;
                }
            }
        }
        try testing.expectEqual(null, words.next());
        if (!(worst < 1e-5)) {
            bad = true;
            std.debug.print("{t} {d}: off by {e} of {d} at {d}\n", .{ s.parameters.model, turn % 3, worst, loudest, at });
        }
    }
    try testing.expectEqual(28 * 3, turn);
    try testing.expect(!bad);
}
test "Wolf 16 sounds like the original" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("wolf"), '\n');
    var turn: usize = 0;
    var bad = false;
    while (lines.next()) |line| : (turn += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const synth = try Synth.create(alloc, .wolf16, try std.fmt.parseFloat(f64, words.next().?));
        defer synth.destroy(alloc);
        const s = synth.wolf16;
        var p = drums.Wolf16.Parameters{ .one_shot = 0 };
        inline for (@typeInfo(drums.Wolf16.Parameters).@"struct".field_names) |name| {
            // The original has one machine only, which stays the default.
            const newer = comptime for ([_][]const u8{ "source", "one_shot", "model", "loop", "loop_from", "loop_to", "loop_fade", "touch", "filter_mode", "filter_env" }) |x| {
                if (std.mem.eql(u8, name, x)) break true;
            } else false;
            if (newer) continue;
            const word = words.next().?;
            const field = &@field(p, name);
            field.* = if (@TypeOf(field.*) == i32) try std.fmt.parseInt(i32, word, 10) else try std.fmt.parseFloat(f32, word);
        }
        s.setParameters(p);
        try testing.expectEqualStrings("|", words.next().?);
        var worst: f64 = 0;
        var at: usize = 0;
        for (0..20000) |frame| {
            switch (frame) {
                0 => synth.trigger(1, 36, false),
                3000 => synth.trigger(0.5, 36, false),
                9000 => synth.release(),
                14000 => synth.trigger(0.25, 36, false),
                else => {},
            }
            const x = synth.next();
            if (frame % 397 != 5) continue;
            for (x) |y| {
                const off = @abs(y - try std.fmt.parseFloat(f64, words.next().?));
                if (off <= worst) continue;
                worst = off;
                at = frame;
            }
        }
        try testing.expectEqual(null, words.next());
        if (worst < 0.0005) continue;
        bad = true;
        std.debug.print("wolf {d}: off by {e} at {d}\n", .{ turn, worst, at });
    }
    try testing.expectEqual(24, turn);
    try testing.expect(!bad);
}
test "Wolf 16 reads the blocks of the console like the original" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("wolf-brr"), '\n');
    var bytes: [9 * 128]u8 = undefined;
    var words = std.mem.tokenizeScalar(u8, lines.next().?, ' ');
    for (&bytes) |*b| b.* = try std.fmt.parseInt(u8, words.next().?, 10);
    var out: [16 * 128]i16 = undefined;
    drums.Wolf16.Squeezed.read(&bytes, &out);
    words = std.mem.tokenizeScalar(u8, lines.next().?, ' ');
    for (out) |x| try testing.expectEqual(try std.fmt.parseInt(i16, words.next().?, 10), x);
    try testing.expectEqual(null, words.next());
}
test "Wolf 16 plays a loaded sound from the next hit on, and gives all of them back" {
    const Own = drums.Wolf16.Own;
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    s.setParameters(.{ .source = .own, .drop = 0, .sustain = 1, .cutoff = 1, .drive = 0 });
    // Without a sound there is silence.
    synth.trigger(1, 36, false);
    try testing.expect(!synth.active());
    try testing.expectEqual(0, synth.next()[0]);
    const x = try alloc.alloc(f32, 24000);
    defer alloc.free(x);
    // Half a second of a tone, with twice the pitch each time.
    var made: [4]*Own = undefined;
    for (&made, 0..) |*own, k| {
        for (x, 0..) |*y, i| y.* = 0.8 * @sin(@as(f32, @floatFromInt(i << @intCast(k))) * 0.05);
        own.* = try Own.init(alloc, "Tone", 48000, x);
    }
    const crossings = struct {
        fn f(y: Synth) !usize {
            var n: usize = 0;
            var last: f64 = 0;
            var end: usize = 0;
            for (0..30000) |i| {
                const v = y.next()[0];
                n += @intFromBool(last < 0 and v >= 0);
                last = v;
                if (@abs(v) > 0.01) end = i;
            }
            // It plays to its end and no further.
            try testing.expect(end > 23000 and end < 24500);
            return n;
        }
    }.f;
    s.load(made[0]);
    synth.trigger(1, 36, false);
    try testing.expectApproxEqAbs(191, @as(f64, @floatFromInt(try crossings(synth))), 4);
    synth.trigger(1, 36, false);
    // Loading leaves alone what sounds, and the second of these is never heard.
    s.load(made[1]);
    s.load(made[2]);
    try testing.expectApproxEqAbs(191, @as(f64, @floatFromInt(try crossings(synth))), 4);
    synth.trigger(1, 36, false);
    try testing.expectApproxEqAbs(764, @as(f64, @floatFromInt(try crossings(synth))), 6);
    s.load(made[3]);
    try testing.expectEqual(made[3], s.latest.?);
}
test "a sound that somebody loads is cut to size, and damaged ones are refused" {
    const Own = drums.Wolf16.Own;
    const x = try alloc.alloc(f32, 40000);
    defer alloc.free(x);
    @memset(x, 0.5);
    const own = try Own.init(alloc, "Ein sehr langer Name für einen Klang, ü" ++ "äöüäöüäöüäöü", 1000, x);
    defer own.destroy();
    try testing.expectEqual(30000, own.sample.data.len);
    try testing.expect(own.name().len <= 48 and std.unicode.utf8ValidateSlice(own.name()));
    const again = try Own.restore(alloc, "\xff", 1000, 30000, own.bytes);
    defer again.destroy();
    try testing.expectEqualStrings("Sample", again.name());
    try testing.expectEqualSlices(i16, own.sample.data, again.sample.data);
    try testing.expectError(error.NotASound, Own.restore(alloc, "", 1000, 29000, own.bytes));
    try testing.expectError(error.NotASound, Own.restore(alloc, "", 1, 30000, own.bytes));
    try testing.expectError(error.NotASound, Own.restore(alloc, "", 1000, 0, ""));
    try testing.expectError(error.NotASound, Own.init(alloc, "", 1000, x[0..7]));
}
test "every sound of Wolf 16 is heard, ends, and differs from the others" {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    var before: f64 = 0;
    for (std.enums.values(drums.Wolf16.Source)) |source| {
        if (source == .own) continue;
        s.setParameters(.{ .source = source, .drop = 0 });
        synth.trigger(1, 36, false);
        // It ends by itself, not by the end of a note.
        synth.release();
        var peak: f64 = 0;
        var sum: f64 = 0;
        for (0..48000 * 2) |i| {
            const x = synth.next();
            peak = @max(peak, @abs(x[0]));
            if (i < 4000) sum += x[0] * x[0];
        }
        errdefer std.debug.print("{t}: peak {d}, sum {d}\n", .{ source, peak, sum });
        try testing.expect(peak > 0.2 and peak <= 1);
        try testing.expect(!synth.active());
        try testing.expect(@abs(sum - before) > 0.5);
        before = sum;
    }
}
/// How often a sound swings up in so many frames, from well below zero to well
/// above it.
fn rises(s: *drums.Wolf16, frames: usize) usize {
    var n: usize = 0;
    var low = false;
    for (0..frames) |_| {
        const v = s.next()[0];
        if (v < -0.1) low = true;
        if (!low or v < 0.1) continue;
        low = false;
        n += 1;
    }
    return n;
}
/// How much of a frequency there is.
fn strength(x: []const f64, hz: f64) f64 {
    var a: f64 = 0;
    var b: f64 = 0;
    for (x, 0..) |v, i| {
        const t = std.math.tau * hz * @as(f64, @floatFromInt(i)) / 48000;
        a += v * @cos(t);
        b += v * @sin(t);
    }
    return 2 * @sqrt(a * a + b * b) / @as(f64, @floatFromInt(x.len));
}
/// A sampler with two seconds of a tone, which plays as long as a key is down.
fn pipe(hz: f64) !Synth {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    errdefer synth.destroy(alloc);
    const x = try alloc.alloc(f32, 96000);
    defer alloc.free(x);
    for (x, 0..) |*y, i| y.* = @floatCast(0.5 * @sin(std.math.tau * hz * @as(f64, @floatFromInt(i)) / 48000));
    synth.wolf16.load(try .init(alloc, "Tone", 48000, x));
    synth.wolf16.setParameters(.{ .source = .own, .drop = 0, .sustain = 1, .cutoff = 1, .drive = 0, .one_shot = 0 });
    return synth;
}
test "all samplers share the sounds that are built in, whichever of them comes first" {
    var all: [8]drums.Wolf16 = @splat(.{});
    var threads: [all.len]std.Thread = undefined;
    for (&threads, &all) |*t, *x| t.* = try std.Thread.spawn(.{}, drums.Wolf16.prepare, .{ x, 48000 });
    for (threads) |t| t.join();
    for (&all) |*x| {
        try std.testing.expectEqual(all[0].samples, x.samples);
        x.deinit();
    }
}
test "Wolf 16 plays every key at its pitch" {
    const synth = try pipe(480);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    for ([_]f32{ 0, 12, 24, -12, -24, 1, 7, -5 }) |shift| {
        s.press(60, shift, 1, 8);
        for (0..960) |_| _ = s.next();
        const n: f64 = @floatFromInt(rises(s, 12000));
        errdefer std.debug.print("{d} half steps: {d}\n", .{ shift, n });
        try testing.expectApproxEqAbs(120 * @exp2(shift / 12), n, 1.5);
        s.lift(60);
        for (0..9600) |_| _ = s.next();
        try testing.expect(!synth.active());
    }
}
test "the keys of a chord on Wolf 16 end on their own" {
    const synth = try pipe(480);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    const shifts = [_]f32{ 0, 4, 7, 12 };
    for (shifts, 0..) |x, k| s.press(@intCast(k), x, 0.5, 8);
    var heard: [4800]f64 = undefined;
    for (0..shifts.len + 1) |up| {
        // The last one that came up has faded by now.
        for (0..4800) |_| _ = s.next();
        for (&heard) |*y| y.* = s.next()[0];
        for (shifts, 0..) |x, k| {
            const loud = strength(&heard, 480 * @exp2(x / 12));
            errdefer std.debug.print("{d} are up, number {d} is at {d}\n", .{ up, k, loud });
            try testing.expect(if (k < up) loud < 0.01 else loud > 0.1);
        }
        if (up < shifts.len) s.lift(@intCast(up));
    }
    try testing.expect(!synth.active());
}
test "Wolf 16 lets the oldest note go when it has no voice left, and first those whose keys are up" {
    const synth = try pipe(480);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    const hands = struct {
        fn f(x: *drums.Wolf16) [3]u16 {
            var out: [3]u16 = undefined;
            for (&out, x.voices[0..3]) |*h, v| h.* = if (v.playing) v.hand else 0;
            std.mem.sort(u16, &out, {}, std.sort.asc(u16));
            return out;
        }
    }.f;
    for (1..4) |k| s.press(@intCast(k), 0, 1, 3);
    try testing.expectEqual([3]u16{ 1, 2, 3 }, hands(s));
    s.press(4, 0, 1, 3);
    try testing.expectEqual([3]u16{ 2, 3, 4 }, hands(s));
    s.lift(3);
    s.press(5, 0, 1, 3);
    try testing.expectEqual([3]u16{ 2, 4, 5 }, hands(s));
    // A key that goes down again takes its own voice.
    s.press(2, 0, 1, 3);
    s.press(6, 0, 1, 3);
    try testing.expectEqual([3]u16{ 2, 5, 6 }, hands(s));
    for (s.voices[3..]) |v| try testing.expect(!v.playing);
}
test "a note of Wolf 16 is like a hit of the original, but does not click where it cuts one off" {
    const drum = try Synth.create(alloc, .wolf16, 48000);
    defer drum.destroy(alloc);
    const keys = try Synth.create(alloc, .wolf16, 48000);
    defer keys.destroy(alloc);
    for (std.enums.values(drums.Wolf16.Source)) |source| {
        if (source == .own) continue;
        for ([_]Synth{ drum, keys }) |s| {
            s.reset();
            s.wolf16.setParameters(.{ .source = source, .crush = 0.2, .bits = 9, .fold = 0.3 });
        }
        var steepest: f64 = 0;
        var cut: f64 = 0;
        var last: f64 = 0;
        for (0..30000) |i| {
            if (i % 2000 == 0 and i < 10000) {
                drum.trigger(0.8, 36, false);
                keys.wolf16.press(36, 0, 0.8, 1);
            }
            const a = drum.next();
            const b = keys.next();
            const since = i % 2000;
            errdefer std.debug.print("{t} at {d}: {d} {d}\n", .{ source, i, a[0], b[0] });
            // Until the second hit there is no difference at all.
            if (i < 2000) try testing.expectEqual(a, b) else if (since > 1000) try testing.expectApproxEqAbs(a[0], b[0], 0.02);
            const step = @abs(b[0] - last);
            last = b[0];
            if (since < 3 and i >= 2000 and i < 10000) cut = @max(cut, step) else steepest = @max(steepest, step);
        }
        errdefer std.debug.print("{t}: a step of {d} where it cuts, {d} elsewhere\n", .{ source, cut, steepest });
        try testing.expect(cut < 0.05);
    }
}
fn sine(s: *drums.Wolf16, hz: f32, frames: usize) !void {
    const x = try alloc.alloc(f32, frames);
    defer alloc.free(x);
    for (x, 0..) |*v, i| v.* = 0.5 * @sin(std.math.tau * hz * @as(f32, @floatFromInt(i)) / 48000);
    s.load(try .init(alloc, "Sine", 48000, x));
}
const flat = drums.Wolf16.Parameters{ .source = .own, .model = .clean, .drop = 0, .sustain = 1, .release = 20, .cutoff = 1, .drive = 0, .one_shot = 0, .touch = 1 };
test "a loop holds a short sound for as long as its key, without a click, either way round" {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    try sine(s, 440, 9600);
    for ([_]drums.Wolf16.Loop{ .forward, .swing }) |way| for ([_]i32{ 0, 1 }) |reverse| for ([_]f32{ 0, 0.2 }) |fades| {
        var p = flat;
        p.loop = way;
        p.reverse = reverse;
        // The ends lie anywhere in a cycle.
        p.loop_from = 0.313;
        p.loop_to = 0.777;
        p.loop_fade = fades;
        s.setParameters(p);
        s.press(1, 0, 1, 8);
        var last: f64 = 0;
        var jump: f64 = 0;
        var quiet: usize = 0;
        for (0..96000) |i| {
            const y = s.next()[0];
            if (i > 1000) jump = @max(jump, @abs(y - last));
            quiet = if (@abs(y) < 0.01) quiet + 1 else 0;
            try expect(quiet < 200);
            last = y;
        }
        // The sine itself moves by up to 0.06 of its height in one frame.
        try expect(jump < 0.06);
        s.lift(1);
        for (0..2000) |_| _ = s.next();
        for (0..200) |_| try expect(@abs(s.next()[0]) < 0.001);
    };
    // A click with the mouse is never let go, so it does not go round.
    s.triggerAs(1, .{ .once = true });
    for (0..12000) |_| _ = s.next();
    try expect(!s.voices[0].playing);
}
test "the loop that a file knows counts to the frame, until somebody moves its ends" {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    try sine(s, 480, 9600);
    s.latest.?.loop = .{ 1000, 1100 };
    var p = flat;
    p.loop = .forward;
    s.setParameters(p);
    s.press(1, 0, 1, 1);
    for (0..3000) |_| _ = s.next();
    try expect(s.voices[0].position >= 1000 and s.voices[0].position < 1100);
    p.loop_from = 0.5;
    s.setParameters(p);
    for (0..9600) |_| _ = s.next();
    try expect(s.voices[0].position >= 4799);
}
test "a loop stays in the part that is played, and one that lies outside of it is that part" {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    try sine(s, 480, 9600);
    // The file knows a loop near its end, and only the first half is played.
    s.latest.?.loop = .{ 8000, 8600 };
    var p = flat;
    p.loop = .forward;
    p.end = 0.5;
    s.setParameters(p);
    s.press(1, 0, 1, 1);
    for (0..20000) |_| {
        _ = s.next();
        try expect(s.voices[0].position <= 4800);
    }
    try expect(s.voices[0].playing);
    s.lift(1);
    for (0..4000) |_| _ = s.next();
    // The same for ends that somebody has set: the second half, and a loop in the first.
    p.start = 0.6;
    p.end = 1;
    p.loop_from = 0.1;
    p.loop_to = 0.3;
    s.setParameters(p);
    s.press(1, 0, 1, 1);
    var low: f64 = 9600;
    var high: f64 = 0;
    for (0..20000) |i| {
        _ = s.next();
        if (i < 10000) continue;
        low = @min(low, s.voices[0].position);
        high = @max(high, s.voices[0].position);
    }
    // It goes round through all of it, not through a few frames at its beginning.
    try expect(low >= 5700 and high > 9000);
}
test "a sampler gets louder and brighter as its keys are held harder, each on its own" {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    try sine(s, 2000, 48000);
    var p = flat;
    p.cutoff = 0.5;
    p.output = 0.5;
    s.setParameters(p);
    var loud: [3]f64 = @splat(0);
    for (&loud, 0..) |*most, turn| {
        s.reset();
        s.press(1, 0, 0.3, 8);
        if (turn == 1) s.hold(2, 1);
        if (turn == 2) s.hold(1, 1);
        for (0..9600) |i| {
            const y = @abs(s.next()[0]);
            if (i > 4800) most.* = @max(most.*, y);
        }
    }
    try expect(@abs(loud[0] - loud[1]) < 1e-9);
    try expect(loud[2] > 3 * loud[0]);
}
test "a pack finds the sound for the key and the strength, at its pitch, and equal ones take turns" {
    const W = drums.Wolf16;
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    var owns: [3]*W.Own = undefined;
    // Each is another cycle, so that it can be told apart.
    for (&owns, [_]usize{ 100, 200, 50 }) |*own, cycle| {
        var x: [48000]f32 = undefined;
        for (&x, 0..) |*v, i| v.* = 0.5 * @sin(std.math.tau * @as(f32, @floatFromInt(i % cycle)) / @as(f32, @floatFromInt(cycle)));
        own.* = try .init(alloc, "Part", 48000, &x);
    }
    s.give(try .create(alloc, &.{
        .{ .own = owns[0], .low = 0, .high = 59, .loud = 60, .root = 48 },
        .{ .own = owns[1], .low = 0, .high = 59, .soft = 61, .root = 48 },
        .{ .own = owns[2], .low = 60, .high = 70, .root = 60 },
        .{ .own = owns[1], .low = 60, .high = 70, .root = 60 },
    }));
    for (owns) |own| own.destroy();
    s.setParameters(flat);
    const Case = struct { shift: f32, velocity: f64, cycle: f64 };
    for ([_]Case{
        .{ .shift = -12, .velocity = 0.3, .cycle = 100 }, .{ .shift = -12, .velocity = 0.9, .cycle = 200 },
        // An octave below its own key.
        .{ .shift = -24, .velocity = 0.3, .cycle = 200 }, .{ .shift = 0, .velocity = 0.5, .cycle = 50 },
        .{ .shift = 0, .velocity = 0.5, .cycle = 200 },
    }) |c| {
        s.reset();
        s.press(1, c.shift, c.velocity, 8);
        var ups: usize = 0;
        var was: f64 = 0;
        for (0..24000) |i| {
            const y = s.next()[0];
            if (i > 0 and was <= 0 and y > 0) ups += 1;
            was = y;
        }
        const want: f64 = 24000 / c.cycle;
        try expect(@abs(@as(f64, @floatFromInt(ups)) - want) <= 2);
    }
    // No sound is there for the keys above.
    s.reset();
    s.press(1, 30, 1, 8);
    try expect(!s.isActive());
}

test "default drum pads have headroom on a second strike across sample rates" {
    for ([_]usize{ 44100, 48000, 96000 }) |rate| {
        for (drums.titles.voices) |voice| {
            const s = try Synth.create(alloc, voice.kind, @floatFromInt(rate));
            defer s.destroy(alloc);
            const controls = drums.controls(voice.kind);
            var values: [32]i32 = undefined;
            for (controls, 0..) |c, i| values[i] = c.initial;
            s.set(values[0..controls.len]);
            const gain = drums.trim(s);
            var peak: f64 = 0;
            errdefer std.debug.print("{s} at {d} Hz, peak {d}\n", .{ voice.name, rate, peak });
            s.trigger(1, 36, false);
            for (0..rate) |frame| {
                if (frame == rate / 4) s.trigger(0.66, 36, false);
                if (!s.active()) continue;
                const pair = s.next();
                const mono = 0.5 * (pair[0] + pair[1]) * gain;
                try expect(std.math.isFinite(mono));
                peak = @max(peak, @abs(mono));
            }
            try expect(peak > 0.00001 and peak < 1);
        }
    }
}
