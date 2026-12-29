const std = @import("std");
const drums = @import("root.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const voices = [_]drums.Kind{ .dust_kick, .dust_snare, .dust_hat, .pulsar_kick, .pulsar_snare, .drumskin };

test "Canyon voices reset exactly, respond to velocity and decay to silence" {
    for (voices) |kind| {
        errdefer std.debug.print("Voice {s}\n", .{drums.name(kind)});
        const s = try drums.Synth.create(std.testing.allocator, kind, 48000);
        defer s.destroy(std.testing.allocator);
        try expect(!s.active());
        s.trigger(1, 36, false);
        try expect(s.active());
        var loud: [3072][2]f64 = undefined;
        var peak: f64 = 0;
        for (&loud) |*x| {
            x.* = s.next();
            for (x.*) |y| peak = @max(peak, @abs(y));
        }
        try expect(peak > 0.15 and peak <= 1);
        s.reset();
        var initial: [12]i32 = undefined;
        const controls = drums.controls(kind);
        for (controls, 0..) |c, i| initial[i] = c.initial;
        s.set(initial[0..controls.len]);
        s.trigger(1, 36, false);
        for (&loud) |*x| try equal(x.*, s.next());
        for (0..3 * 48000) |_| {
            if (!s.active()) break;
            _ = s.next();
        }
        try expect(!s.active());
        try equal([2]f64{ 0, 0 }, s.next());
        s.reset();
        s.trigger(0.20, 36, false);
        var soft: f64 = 0;
        for (0..loud.len) |_| for (s.next()) |x| {
            soft = @max(soft, @abs(x));
        };
        try expect(soft > 0 and soft < peak * 0.65);
    }
}

test "Canyon voice limits, fast rolls and automation stay bounded at different sample rates" {
    for (voices) |kind| {
        for ([_]f64{ 8000, 44100, 96000 }) |rate| {
            const s = try drums.Synth.create(std.testing.allocator, kind, rate);
            defer s.destroy(std.testing.allocator);
            const controls = drums.controls(kind);
            for (0..4) |pass| {
                var knobs: [12]i32 = undefined;
                for (controls, 0..) |c, i| knobs[i] = if (pass == 0) c.min else if (pass == 1 or pass == 2 and i % 2 == 0) c.max else c.initial;
                s.set(knobs[0..controls.len]);
                for (0..1500) |i| {
                    if (i < 24 or i % 137 == 0) s.trigger(1, 47, false);
                    for (s.next()) |x| try expect(std.math.isFinite(x) and @abs(x) <= 1);
                }
            }
        }
    }
}

test "Pulsar drums settle onto the selected note after the pitch and FM transients" {
    for ([_]drums.Kind{ .pulsar_kick, .pulsar_snare }) |kind| {
        const s = try drums.Synth.create(std.testing.allocator, kind, 48000);
        defer s.destroy(std.testing.allocator);
        // A2 plus 50 cents, transient FM at a noninteger ratio, dry tail.
        s.set(&.{ 9, 2, 50, 2500, 317, 94, 86, 80, 0, 80 });
        s.trigger(1, 44, false);
        var first: ?usize = null;
        var last: usize = 0;
        var cycles: usize = 0;
        var before: f64 = 0;
        for (0..48000) |i| {
            const x = s.next()[0];
            if (i > 24000 and before <= 0 and x > 0) {
                if (first == null) first = i else cycles += 1;
                last = i;
            }
            before = x;
        }
        try expect(cycles > 50);
        const hz = 48000 * @as(f64, @floatFromInt(cycles)) / @as(f64, @floatFromInt(last - first.?));
        try std.testing.expectApproxEqRel(110 * @exp2(@as(f64, 0.5) / 12), hz, 0.003);
    }
}

test "Drumskin changes resonances with the shell, strike position and wires" {
    var s = drums.Drumskin{};
    s.prepare(48000);
    var tones: [3]f64 = @splat(0);
    for (std.enums.values(drums.Drumskin.Shell), &tones) |shell, *brightness| {
        s.setParameters(.{ .shell = shell });
        s.reset();
        s.trigger(0.86);
        var last: f64 = 0;
        var energy: f64 = 0;
        for (0..8192) |_| {
            const x = s.next()[0];
            energy += x * x;
            brightness.* += (x - last) * (x - last);
            last = x;
        }
        brightness.* /= energy;
    }
    try expect(tones[1] > tones[0] and tones[0] > tones[2]);
}

test "Pulsar index adds upper partials to the attack without brightening the tail" {
    for ([_]drums.Kind{ .pulsar_kick, .pulsar_snare }) |kind| {
        const s = try drums.Synth.create(std.testing.allocator, kind, 48000);
        defer s.destroy(std.testing.allocator);
        var brightness: [2][2]f64 = @splat(@splat(0));
        for ([_]i32{ 0, 85 }, &brightness) |depth, *row| {
            s.reset();
            s.set(&.{ 9, 2, 0, 1800, 300, depth, 250, 0, 0, 80 });
            s.trigger(1, 36, false);
            for (row, 0..) |*slope, part| {
                if (part == 1) for (0..22000) |_| {
                    _ = s.next();
                };
                var previous = s.next()[0];
                var energy: f64 = 0;
                for (0..2400) |_| {
                    const x = s.next()[0];
                    slope.* += (x - previous) * (x - previous);
                    energy += x * x;
                    previous = x;
                }
                slope.* /= energy;
            }
        }
        try expect(brightness[1][0] > 3 * brightness[0][0]);
        try std.testing.expectApproxEqRel(brightness[0][1], brightness[1][1], 0.12);
    }
}
