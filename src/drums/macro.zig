//! Single-hit pad adapters for the percussion engines in Chameleon.
//! Reuse the oscillator itself, including the noise seed and the resonator bank.
const std = @import("std");
const Macro = @import("synth").Macro;
const hit = @import("strike.zig");
const Control = @import("control.zig");

pub const Kick = Voice(.kick, 54, 460, "DROP", "SWEEP", "DRIVE");
pub const Snare = Voice(.snare, 190, 210, "RATIO", "WIRES", "RATTLE");
pub const Hat = Voice(.hat, 390, 170, "METALS", "BRIGHT", "NOISE");
pub const Bell = Voice(.bell, 510, 680, "PLACE", "BRIGHT", "SHAPE");

fn Voice(comptime engine: Macro.Engine, comptime pitch: i32, comptime decay: i32, comptime a: []const u8, comptime b: []const u8, comptime c: []const u8) type {
    return struct {
        const Self = @This();
        pub const Parameters = struct {
            pitch: f32 = pitch,
            decay: f32 = @as(f32, decay) / 1000,
            harmonics: f32 = 0.3,
            timbre: f32 = 0.5,
            morph: f32 = 0.5,
            accent: f32 = 0.25,
            level: f32 = 0.8,
        };
        pub const controls = [_]Control{
            hit.pitch(24, if (engine == .kick) 200 else 2000, pitch),
            hit.time("decay", "DECAY MS", 20, 2400, decay),
            hit.percent("harmonics", a, 30),
            hit.percent("timbre", b, 50),
            hit.percent("morph", c, 50),
            hit.percent("accent", "ACCENT", 25),
            hit.level,
        };
        parameters: Parameters = .{},
        rate: f32 = 48000,
        ratio: f32 = 1,
        hz: f32 = 0,
        settings: Macro.Params = .{ .engine = engine, .spread = 0 },
        osc: Macro = .{},
        tail: hit.Tail = .{},
        color: f32 = 0,
        remaining: u32 = 0,

        pub fn prepare(s: *Self, rate: f64) void {
            s.rate = @floatCast(hit.safeRate(rate));
            s.reset();
        }
        pub fn reset(s: *Self) void {
            s.* = .{ .parameters = s.parameters, .rate = s.rate, .ratio = s.ratio };
            s.tail.prepare(s.rate);
            s.setParameters(s.parameters);
        }
        fn frequency(s: *Self) void {
            // The macro kick plays two octaves below its input. Snare's
            // lower oscillator runs at 70 percent. Label the actual body Hz.
            const k: f32 = switch (engine) {
                .kick => 4,
                .snare => 1.0 / 0.7,
                else => 1,
            };
            s.hz = std.math.clamp(s.parameters.pitch * k * s.ratio, 10, s.rate * (if (engine == .kick) @as(f32, 0.08) else 0.15));
        }
        pub fn setParameters(s: *Self, p: Parameters) void {
            s.parameters = p;
            s.settings.harmonics = p.harmonics;
            s.settings.timbre = p.timbre;
            s.settings.morph = p.morph;
            s.settings.decay = p.decay;
            s.frequency();
        }
        pub fn tune(s: *Self, by: f64) void {
            s.ratio = @floatCast(@exp2(std.math.clamp(by, -6, 6)));
            s.frequency();
        }
        pub fn trigger(s: *Self, velocity: f64) void {
            const v: f32 = @floatCast(std.math.clamp(velocity, 0, 1));
            s.color = (v - 0.7) * s.parameters.accent;
            s.tail.hit();
            var p = s.settings;
            p.timbre = std.math.clamp(p.timbre + s.color, 0, 1);
            s.osc.strike(&p, s.hz, v, s.rate);
            // Leave time for the slowest mode. A quiet hit can finish earlier in the rack.
            s.remaining = @intFromFloat(@ceil(s.rate * (0.03 + s.settings.decay * (if (engine == .bell) @as(f32, 3) else 2))));
        }
        pub fn isActive(s: *const Self) bool {
            return s.remaining != 0;
        }
        pub fn next(s: *Self) f64 {
            if (!s.isActive()) return 0;
            s.remaining -= 1;
            const pair = s.osc.tick(&s.settings, s.hz, s.color, s.rate);
            const fade = @min(1, @as(f32, @floatFromInt(s.remaining)) / (s.rate * 0.004));
            // Leave room for the wire and pulse transients before the retrigger fade.
            const gain: f32 = switch (engine) {
                .hat => 0.75,
                .snare => 0.8,
                else => 1,
            };
            return s.tail.next((pair[0] + pair[1]) * 0.5 * gain * s.parameters.level * fade);
        }
    };
}

test "macro drums isolate four struck engines with mono output, finite tails and velocity" {
    inline for ([_]type{ Kick, Snare, Hat, Bell }) |VoiceType| {
        var hard = VoiceType{};
        hard.prepare(48000);
        var soft = hard;
        hard.trigger(1);
        soft.trigger(0.1);
        var hi: f64 = 0;
        var lo: f64 = 0;
        for (0..4096) |_| {
            hi += @abs(hard.next());
            lo += @abs(soft.next());
        }
        try std.testing.expect(hi > lo and lo > 0.01 and std.math.isFinite(hi));
        for (0..150000) |_| {
            if (!hard.isActive()) break;
            try std.testing.expect(@abs(hard.next()) <= 1);
        }
        try std.testing.expect(!hard.isActive());
    }
}
