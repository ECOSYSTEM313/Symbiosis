const std = @import("std");
const p = @import("pulse.zig");
const expect = std.testing.expect;
const eq = std.testing.expectEqual;
const all = .{ p.Kick, p.Snare, p.Toms, p.Clap, p.Hat, p.Cymbal, p.Compact, p.Box, p.Valve, p.Lab };

test "every pulse sound has a velocity response, resets deterministically and ends quietly" {
    inline for (all) |T| {
        var synth: T = .{};
        synth.prepare(24000);
        const names: []const []const u8 = T.controls[0].labels orelse &.{"Default"};
        for (names, 0..) |label, i| {
            errdefer std.debug.print("{s} {s}\n", .{ @typeName(T), label });
            var settings = T.Parameters{};
            if (comptime T.controls[0].labels != null) settings.sound = @fromBackingInt(@intCast(i));
            synth.setParameters(settings);
            synth.reset();
            synth.trigger(0);
            try expect(!synth.isActive());
            synth.trigger(1);
            var samples: [1200]f64 = undefined;
            var peak: f64 = 0;
            for (&samples) |*v| {
                v.* = synth.next();
                peak = @max(peak, @abs(v.*));
            }
            errdefer std.debug.print("peak {d}\n", .{peak});
            try expect(peak > 0.16 and peak <= 1);
            var last: f64 = 0;
            for (0..6 * 24000) |_| {
                if (!synth.isActive()) break;
                last = synth.next();
                try expect(@abs(last) <= 1);
            }
            try expect(!synth.isActive());
            try expect(@abs(last) < 0.001);
            try eq(0, synth.next());
            synth.reset();
            synth.trigger(1);
            for (samples) |v| try eq(v, synth.next());
            synth.reset();
            synth.trigger(0.11);
            var soft: f64 = 0;
            for (0..samples.len) |_| soft = @max(soft, @abs(synth.next()));
            try expect(soft > 0 and soft < peak * 0.65);
        }
    }
}

test "pulse knobs agree with defaults and stay bounded through live rate, pitch and mode changes" {
    inline for (all) |T| {
        @setEvalBranchQuota(50000);
        const base = T.Parameters{};
        inline for (T.controls) |knob| {
            const value = @field(base, knob.field);
            if (@typeInfo(@TypeOf(value)) == .@"enum") try eq(knob.initial, @backingInt(value)) else try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(knob.initial)) / @as(f64, @floatFromInt(knob.per)), if (@TypeOf(value) == i32) @as(f64, @floatFromInt(value)) else value, 0.00001);
        }
        for ([_]f64{ 8000, 44100, 192000 }) |rate| {
            var synth: T = .{};
            synth.prepare(rate);
            var dice = std.Random.DefaultPrng.init(333);
            const r = dice.random();
            for (0..8) |pass| {
                var setting = base;
                inline for (T.controls) |knob| {
                    const v = switch (pass) {
                        0 => knob.min,
                        1 => knob.max,
                        else => r.intRangeAtMost(i32, knob.min, knob.max),
                    };
                    const field = &@field(setting, knob.field);
                    if (@typeInfo(@TypeOf(field.*)) == .@"enum") field.* = @fromBackingInt(v) else if (@TypeOf(field.*) == i32) field.* = v else field.* = @as(f64, @floatFromInt(v)) / @as(f64, @floatFromInt(knob.per));
                }
                synth.setParameters(setting);
                for (0..512) |j| {
                    if (j < 6 or j % 121 == 0) synth.trigger(r.float(f64));
                    if (j % 41 == 0) synth.tune(16 * r.float(f64) - 8);
                    const y = synth.next();
                    try expect(std.math.isFinite(y) and @abs(y) <= 1);
                }
            }
        }
    }
}

test "hybrid kick follows pitch after the beater, with no dependence on host rate" {
    for ([_]f64{ 8000, 48000, 96000 }) |rate| {
        var s = p.Kick{};
        s.prepare(rate);
        s.setParameters(.{ .pitch = 55, .sweep = 0, .stick = 0, .decay = 2 });
        s.tune(1);
        s.trigger(1);
        var previous: f64 = 0;
        var n: usize = 0;
        for (0..@intFromFloat(rate * 0.5)) |i| {
            const y = s.next();
            if (i > 0 and y > 0 and previous <= 0) n += 1;
            previous = y;
        }
        try expect(n >= 54 and n <= 56);
    }
}

test "hybrid metal attacks respond to converter depth and keep ringing after attack memory ends" {
    var s = p.Cymbal{};
    s.prepare(32000);
    s.setParameters(.{ .bits = 4 });
    s.trigger(1);
    var rough: [4096]f64 = undefined;
    for (&rough) |*y| y.* = s.next();
    s.reset();
    s.setParameters(.{ .bits = 8 });
    s.trigger(1);
    var change: f64 = 0;
    var tail: f64 = 0;
    for (rough, 0..) |r, i| {
        const y = s.next();
        if (i < 2048) change += @abs(y - r) else if (i > 2100) {
            try std.testing.expectApproxEqAbs(y, r, 1e-12);
            tail += y * y;
        }
    }
    try expect(change > 2 and tail > 1);
}

test "pulse percussion selectors give distinct attacks and decays" {
    inline for (.{ p.Toms, p.Clap, p.Hat, p.Cymbal, p.Compact, p.Box, p.Valve, p.Lab }) |T| {
        var synth: T = .{};
        synth.prepare(24000);
        const names = T.controls[0].labels.?;
        var waves: [names.len][2048]f32 = undefined;
        for (&waves, 0..) |*wave, i| {
            synth.setParameters(.{ .sound = @fromBackingInt(@intCast(i)) });
            synth.reset();
            synth.trigger(1);
            for (wave) |*v| v.* = @floatCast(synth.next());
            for (waves[0..i], 0..) |earlier, j| {
                var difference: f32 = 0;
                for (earlier, wave) |a, b| difference += (a - b) * (a - b);
                errdefer std.debug.print("similar {s} {s} {s}\n", .{ @typeName(T), names[j], names[i] });
                try expect(difference > 0.05);
            }
        }
    }
}

test "valve contact roll finishes after four impulses even when contacts are spread out" {
    var s: p.Valve = .{};
    s.prepare(16000);
    s.setParameters(.{ .sound = .wood, .life = 0.15, .wiper = .roll });
    s.trigger(1);
    for (0..4) |i| {
        var peak: f64 = 0;
        for (0..816) |_| peak = @max(peak, @abs(s.next()));
        try expect(peak > 0.2);
        try eq(@as(u8, @intCast(3 - i)), s.circuit.contacts);
    }
    for (0..1600) |_| _ = s.next();
    try expect(!s.isActive());
}
