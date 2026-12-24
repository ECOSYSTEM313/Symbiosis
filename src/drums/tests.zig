const std = @import("std");
const drums = @import("root.zig");
const Synth = drums.Synth;
const testing = std.testing;
const alloc = testing.allocator;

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
    try testing.expectEqual((drums.count - 2) * 7, turn);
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
            if (comptime std.mem.eql(u8, name, "source") or std.mem.eql(u8, name, "one_shot")) continue;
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
test "every sound of Wolf 16 is heard, ends, and differs from the others" {
    const synth = try Synth.create(alloc, .wolf16, 48000);
    defer synth.destroy(alloc);
    const s = synth.wolf16;
    var before: f64 = 0;
    for (std.enums.values(drums.Wolf16.Source)) |source| {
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
