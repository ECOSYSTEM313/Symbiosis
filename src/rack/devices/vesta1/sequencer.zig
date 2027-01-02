//! Per-key eight-stage control sequencer and bidirectional three-way CV switch.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const cv = v.cv;
const range = v.range;
const rates = [_]f64{ 0.25, 0.5, 1, 2, 3, 4, 8 };
const controls = blk: {
    var p: [35]Module.Param = undefined;
    p[0] = v.choice("STEP", &.{ "1/1", "1/2", "1/4", "1/8", "1/8T", "1/16", "1/32" }, 3);
    p[1] = range("LENGTH", 1, 8, 8);
    p[2] = range("GATE %", 1, 99, 50);
    for (0..8) |i| {
        for ("ABC", 0..) |letter, row| {
            p[3 + row * 8 + i] = range(std.fmt.comptimePrint("{c}{d}", .{ letter, i + 1 }), -100, 100, 0);
        }
        p[27 + i] = v.choice(std.fmt.comptimePrint("STAGE {d}", .{i + 1}), &.{ "Play", "Skip", "Stop" }, 0);
    }
    break :blk p;
};
pub const sequencer = Module.Descriptor{
    .name = "Vesta1 Steps",
    .what = "Three rows × eight",
    .words = "cabinet analog modular step sequencer voltages clock trigger",
    .in = &.{ cv("Run"), cv("Clock"), cv("Reset") },
    .out = &.{ cv("A"), cv("B"), cv("C"), cv("Gate"), cv("Cycle") },
    .params = &controls,
};
pub const router = Module.Descriptor{
    .name = "Vesta1 Relay",
    .what = "Sequential CV switch",
    .words = "cabinet analog modular three way switch selector multiplexer",
    .in = &.{ cv("A"), cv("B"), cv("C"), cv("Step"), cv("Reset"), cv("Send") },
    .out = &.{ cv("Out"), cv("A"), cv("B"), cv("C") },
    .params = &.{ range("WAYS", 2, 3, 3), v.choice("ORDER", &.{ "Forward", "Reverse" }, 0), range("START", 1, 3, 1), range("GLIDE MS", 0, 500, 15), range("DEPTH", -100, 100, 100) },
};
fn value(in: *const Module.Inputs, jack: usize, voice: usize, i: usize) f32 {
    return std.math.clamp(in.cvAt(jack, voice, i), -16, 16);
}

pub const Lane = struct {
    phase: f64 = 0,
    stage: usize = 0,
    running: bool = false,
    clock: bool = false,
    reset: bool = false,
    stopped: bool = false,

    // At most one full traversal, including the all-skipped case.
    fn select(x: *Lane, modes: []const u8, advance: bool) bool {
        var wrapped = false;
        if (advance) x.stage += 1;
        for (0..modes.len) |_| {
            if (x.stage >= modes.len) {
                x.stage = 0;
                wrapped = true;
            }
            if (modes[x.stage] != 1) {
                x.stopped = modes[x.stage] == 2;
                return advance and wrapped;
            }
            x.stage += 1;
        }
        x.stage = 0;
        x.stopped = true;
        return false;
    }
};
pub fn run(lanes: *[sig.voices]Lane, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const rate = rates[@intCast(m.nearest(0))];
    const length: usize = @intCast(m.nearest(1));
    const duty = @as(f64, @floatFromInt(m.nearest(2))) * 0.01;
    const external = in.count[1] != 0;
    const increment = rate * (if (ctx.playing and ctx.increment > 0) ctx.increment / 960 else ctx.tempo / (60 * ctx.rate));
    var modes: [8]u8 = undefined;
    for (&modes, 0..) |*mode, j| mode.* = @intCast(m.nearest(27 + j));
    @memset(lanes[in.voices..], .{});
    for (lanes[0..in.voices], 0..) |*x, voice| {
        for (from..to) |i| {
            const running = in.count[0] == 0 or value(in, 0, voice, i) >= 0.5;
            const clock = value(in, 1, voice, i) >= 0.5;
            const reset = value(in, 2, voice, i) >= 0.5;
            const restart = (running and !x.running) or (reset and !x.reset) or (ctx.jump and i == 0) or x.stage >= length;
            var cycle = false;
            if (restart) {
                x.phase = 0;
                x.stage = 0;
                _ = x.select(modes[0..length], false);
            } else if (running and !x.stopped and (if (external) clock and !x.clock else x.phase >= 1 - 1e-10)) {
                x.phase = if (external) 0 else @max(0, x.phase - 1);
                cycle = x.select(modes[0..length], true);
            }
            x.running = running;
            x.clock = clock;
            x.reset = reset;
            inline for (0..3) |row| m.out[row].cv.data[voice][i] = m.smooth[3 + 8 * row + x.stage] * 0.01;
            const open = if (external) clock else x.phase < duty;
            m.out[3].cv.data[voice][i] = if (running and !x.stopped and open) 1 else 0;
            m.out[4].cv.data[voice][i] = if (cycle) 1 else 0;
            if (running and !external and !x.stopped) x.phase += increment;
        }
    }
}
pub const Switch = struct {
    selected: usize = 0,
    initialized: bool = false,
    step: bool = false,
    reset: bool = false,
    level: f32 = 0,
};
pub fn route(lanes: *[sig.voices]Switch, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const ways: usize = @intCast(m.nearest(0));
    const distance = if (m.nearest(1) == 0) @as(usize, 1) else ways - 1;
    const first = @min(ways - 1, @as(usize, @intCast(m.nearest(2) - 1)));
    const ms = m.smooth[3];
    const k = if (ms <= 0) 1 else 1 - @exp(-1000 / (ms * m.rate));
    @memset(lanes[in.voices..], .{});
    for (lanes[0..in.voices], 0..) |*x, voice| {
        for (from..to) |i| {
            const step = value(in, 3, voice, i) >= 0.5;
            const reset = value(in, 4, voice, i) >= 0.5;
            if (!x.initialized or (ctx.jump and i == 0) or (reset and !x.reset) or x.selected >= ways) {
                x.selected = first;
            } else if (step and !x.step) x.selected = (x.selected + distance) % ways;
            const target = value(in, x.selected, voice, i) * m.smooth[4] * 0.01;
            x.level = if (x.initialized) x.level + k * (target - x.level) else target;
            m.out[0].cv.data[voice][i] = x.level;
            inline for (0..3) |j| m.out[j + 1].cv.data[voice][i] = if (j == x.selected) value(in, 5, voice, i) else 0;
            x.initialized = true;
            x.step = step;
            x.reset = reset;
        }
    }
}
