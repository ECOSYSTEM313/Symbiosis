//! One verified live input channel, scaled from the interface's bipolar
//! sample range into volts and then into the rack's pitch and gate units.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const CvInput = @This();

pub const about: Module.Descriptor = .{
    .name = "CV In",
    .what = "Enable in AUDIO",
    .words = "control voltage external hardware modular eurorack pitch gate modulation envelope follower volts",
    .in = &.{},
    .out = &.{
        .{ .name = "Pitch", .type = .cv },
        .{ .name = "Gate", .type = .cv },
        .{ .name = "Mod", .type = .cv },
        .{ .name = "Env", .type = .cv },
        .{ .name = "Volts", .type = .cv },
    },
    .params = &.{
        .{ .name = "INPUT", .min = 1, .max = sig.inputs, .initial = 1, .fixed = true },
        .{ .name = "FULL V", .min = 250, .max = 12000, .initial = 10000, .digits = 3, .fixed = true },
        .{ .name = "ZERO mV", .min = -500, .max = 500, .initial = 0, .fixed = true },
        .{ .name = "ROOT", .max = 127, .initial = 60, .fixed = true },
        .{ .name = "GATE V", .min = 1, .max = 100, .initial = 15, .digits = 1 },
        .{ .name = "RANGE V", .min = 1, .max = 120, .initial = 50, .digits = 1 },
        .{ .name = "ATK MS", .min = 1, .max = 1000, .initial = 5, .log = true },
        .{ .name = "REL MS", .min = 1, .max = 5000, .initial = 100, .log = true },
    },
};

channel: ?usize = null,
gate: bool = false,
envelope: f32 = 0,
meter: std.atomic.Value(u32) = .init(0),
seen: u32 = 0, // UI thread only.

/// One atomic reading so the channel, voltage and gate always correspond.
pub const Reading = packed struct(u32) {
    mv: i16 = 0,
    input: u9 = 0, // One-based, including channel 256. Zero means no live samples.
    gate: bool = false,
    peak: bool = false,
    padding: u5 = 0,
};

pub fn reading(x: *const CvInput) Reading {
    return @bitCast(x.meter.load(.monotonic));
}
pub fn changed(x: *CvInput) bool {
    const fresh = x.meter.load(.monotonic);
    if (fresh == x.seen) return false;
    x.seen = fresh;
    return true;
}
fn reset(x: *CvInput, channel: ?usize) void {
    x.channel = channel;
    x.gate = false;
    x.envelope = 0;
}

fn silence(x: *CvInput, m: *Module, from: usize, to: usize) void {
    x.reset(null);
    x.meter.store(0, .monotonic);
    for (m.out) |*out| {
        // A missing pitch cable must not trigger a transposed 0 V note.
        out.cv.voices = 0;
        @memset(out.cv.data[0][from..to], 0);
    }
}

pub fn process(x: *CvInput, m: *Module, ctx: *const sig.Context, from: usize, to: usize) void {
    const input = ctx.input orelse return x.silence(m, from, to);
    const channel: usize = @intCast(m.get(0) - 1);
    if (m.offline or input.bare or !input.cv_enabled or channel >= input.count) return x.silence(m, from, to);
    // The tuning return belongs to the sweep. A zeroed sample alone
    // can still produce a pitch or gate through a nonzero offset.
    if (ctx.sides) |s| if (s.calibration) |tap| {
        if (tap.channel == channel) return x.silence(m, from, to);
    };
    if (x.channel != channel) x.reset(channel);
    for (m.out) |*out| out.cv.voices = 1;
    const full = @as(f32, @floatFromInt(m.get(1))) / 1000;
    const zero = @as(f32, @floatFromInt(m.get(2))) / 1000;
    const root = @as(f32, @floatFromInt(m.get(3) - 60)) / 12;
    const high = m.heard(4) / 10;
    const range = m.heard(5) / 10;
    const attack = 1 - @exp(-1000 / (m.rate * m.heard(6)));
    const release = 1 - @exp(-1000 / (m.rate * m.heard(7)));
    for (from..to) |i| {
        const sample = input.data[channel][i];
        if (!std.math.isFinite(sample)) {
            x.gate = false;
            x.envelope = 0;
            for (m.out) |*out| out.cv.data[0][i] = 0;
            continue;
        }
        const volts = std.math.clamp(sample, -1, 1) * full + zero;
        // Schmitt trigger. A falling signal has to cross the lower
        // threshold before a noisy rising edge can retrigger the gate.
        if (volts >= high) x.gate = true else if (volts <= high * 0.5) x.gate = false;
        const mod = std.math.clamp(volts / range, -1, 1);
        const level = @abs(mod);
        x.envelope += (level - x.envelope) * (if (level > x.envelope) attack else release);
        m.out[0].cv.data[0][i] = volts + root;
        m.out[1].cv.data[0][i] = @floatFromInt(@intFromBool(x.gate));
        m.out[2].cv.data[0][i] = mod;
        m.out[3].cv.data[0][i] = x.envelope;
        m.out[4].cv.data[0][i] = volts;
    }
    if (to > from) {
        const v = m.out[4].cv.data[0][to - 1];
        const sample = input.data[channel][to - 1];
        const show = Reading{
            .mv = @intFromFloat(@round(v * 1000)),
            .input = @intCast(channel + 1),
            .gate = x.gate,
            .peak = !std.math.isFinite(sample) or @abs(sample) >= 0.999,
        };
        x.meter.store(@bitCast(show), .monotonic);
    }
}
