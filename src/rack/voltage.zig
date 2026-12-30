//! One sink per voltage. The patch chooses a logical bus and a signal.
//! Only the live interface can assign a physical socket and arm it.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Voltage = @This();

const Mode = enum { pitch, gate, mod, clock, run, reset };
pub const about: Module.Descriptor = .{
    .name = "CV Out",
    .what = "Arm in AUDIO",
    .words = "control voltage external hardware modular eurorack pitch gate modulation clock ppqn run reset",
    .in = &.{
        .{ .name = "Pitch", .type = .cv },
        .{ .name = "Gate", .type = .cv },
        .{ .name = "Mod", .type = .cv },
    },
    .out = &.{},
    .params = &.{
        .{ .name = "BUS", .labels = &.{ "A", "B", "C", "D", "E", "F", "G", "H" }, .max = sig.Voltage.buses - 1, .initial = 0, .fixed = true },
        .{ .name = "MODE", .labels = &.{ "Pitch", "Gate", "Mod", "Clock", "Run", "Reset" }, .max = 5, .initial = 0, .fixed = true },
        .{ .name = "VOICE", .min = 1, .max = sig.voices, .initial = 1, .fixed = true },
        .{ .name = "ROOT", .max = 127, .initial = 60, .fixed = true },
        .{ .name = "LEVEL V", .max = 100, .initial = 50, .digits = 1, .fixed = true },
        .{ .name = "PPQN", .min = 1, .max = 48, .initial = 4, .fixed = true },
    },
};

reset_left: usize = 0,

pub fn process(v: *Voltage, m: *const Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (!ctx.playing or m.offline or ctx.sides == null or ctx.sides.?.cv == null) {
        v.reset_left = 0;
        return;
    }
    const sides = ctx.sides.?;
    const cv = sides.cv.?;
    if (sides.at + to > sides.frames) return;
    const bus: u3 = @intCast(m.get(0));
    const mode: Mode = @fromBackingInt(@intCast(m.get(1)));
    const voice: usize = @intCast(m.get(2) - 1);
    // The rack measures pitch in octaves relative to middle C (MIDI 60).
    const bias = @as(f32, @floatFromInt(60 - m.get(3))) / 12;
    const high = @as(f32, @floatFromInt(m.get(4))) * 0.1;
    const ppqn: f64 = @floatFromInt(m.get(5));
    const shift: f64 = @floatFromInt(ctx.shift);
    if (mode != .reset) v.reset_left = 0;
    if (mode == .reset and from == 0 and (ctx.jump or ctx.leap)) {
        v.reset_left = @intFromFloat(@ceil(ctx.rate * 0.005));
    }
    for (from..to) |i| {
        const value: f32 = switch (mode) {
            .pitch, .gate, .mod => blk: {
                const jack = @backingInt(mode);
                if (voice >= in.count[jack]) break :blk std.math.nan(f32);
                // As it comes: what is no number is not sent out at all, and nothing
                // that is far out may be taken for a voltage.
                const x = in.get(jack, voice, i)[0];
                if (!(@abs(x) <= Module.Inputs.most)) break :blk std.math.nan(f32);
                break :blk switch (mode) {
                    .pitch => x + bias,
                    .gate => if (x >= 0.5) high else 0,
                    .mod => x * high,
                    else => unreachable,
                };
            },
            .clock => blk: {
                // Derive both edges from musical time, including the exact
                // ramp curve. No integer rounding of fractional tick periods.
                const pulse = (ctx.at(@floatFromInt(i)) - shift + 0.000001) * ppqn / 960;
                break :blk if (pulse - @floor(pulse) < 0.5) high else 0;
            },
            .run => high,
            .reset => if (v.reset_left != 0) high else 0,
        };
        v.reset_left -|= 1;
        const frame = sides.at + i;
        cv.put(bus, frame, value);
        if (mode == .pitch) cv.pitch[frame] |= cv.active[frame] & (@as(u8, 1) << bus);
    }
}
