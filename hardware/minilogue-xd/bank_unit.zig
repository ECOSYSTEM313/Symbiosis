//! One compile-time selected voice per package. No interpreter or dynamic
//! allocation in a hardware voice. The six USER knobs are percentages.
const catalog = @import("catalog.zig");
const pitchStep = @import("osc.zig").pitchStep;

pub fn Adapter(comptime m: type) type {
    return struct {
        const Self = @This();
        engine: m.Voice = .{},
        p: [8]f32 = defaults(),
        fn defaults() [8]f32 {
            var p: [8]f32 = @splat(0.5);
            for (m.spec.defaults, 0..) |v, i| p[i] = @as(f32, @floatFromInt(v)) * 0.01;
            return p;
        }
        pub fn set(v: *Self, index: u16, value: u16) void {
            if (index >= 8) return;
            v.p[index] = if (index < 6) @as(f32, @floatFromInt(@min(100, value))) * 0.01 else @as(f32, @floatFromInt(@min(1023, value))) * (1.0 / 1023.0);
        }
        pub fn trigger(v: *Self) void {
            if (@hasDecl(m.Voice, "trigger")) v.engine.trigger() else v.engine = .{};
        }
        pub fn render(v: *Self, pitch: u16, lfo: i32, out: []i32) void {
            if (out.len == 0) return;
            var p = v.p;
            p[6] = @max(0, @min(1, p[6] + @as(f32, @floatFromInt(lfo)) * 0x1p-31));
            v.engine.render(pitchStep(pitch), p, out);
        }
    };
}
pub const BankVoice = Adapter(catalog.voices[@import("choice").index]);
comptime {
    if (!@import("builtin").is_test) _ = @import("unit.zig");
}

test "every bank voice rings at factory zero, default and full parameters and survives a retrigger" {
    const std = @import("std");
    inline for (catalog.voices) |m| {
        const V = Adapter(m);
        try std.testing.expect(@sizeOf(V) < 23552);
        var v = V{};
        var chunk: [64]i32 = undefined;
        for (0..3) |trial| {
            v = .{};
            v.trigger();
            if (trial != 1) for (0..8) |i| v.set(@intCast(i), if (trial == 0) 0 else 1023);
            var peak: u64 = 0;
            var energy: f64 = 0;
            var crossings: usize = 0;
            var last: i32 = 0;
            for (0..250) |_| {
                v.render(60 << 8, 0, &chunk);
                for (chunk) |sample| {
                    peak = @max(peak, @abs(@as(i64, sample)));
                    if (sample > 0 and last <= 0) crossings += 1;
                    last = sample;
                    const f = @as(f64, @floatFromInt(sample)) * 0x1p-31;
                    energy += f * f;
                }
            }
            if (trial == 1) std.debug.print("{s}  {d} B  peak {d:.3} rms {d:.3} crossings {d}\n", .{ m.spec.name, @sizeOf(V), @as(f64, @floatFromInt(peak)) * 0x1p-31, @sqrt(energy / 16000), crossings });
            if (peak < 2000000 or crossings < 2) {
                std.debug.print("Check {s} trial {d}, peak {d}, crossings {d}\n", .{ m.spec.name, trial, peak, crossings });
                return error.SilentVoice;
            }
            try std.testing.expect(peak <= 2126010000);
            v.trigger();
            for ([_]u16{ 0, 12 << 8, 48 << 8, 69 << 8, 96 << 8, 127 << 8, 65535 }) |pitch| {
                for (0..65) |size| v.render(pitch, if (size % 2 == 0) std.math.minInt(i32) else std.math.maxInt(i32), chunk[0..size]);
            }
        }
    }
}
