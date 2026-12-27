//! Eight knobs that lead others. Each of them holds the reins of as many settings as
//! somebody likes, anywhere in the rack: in our own modules, on the pads of a drum rack
//! and in plug-ins. Every rein has a way of its own, so one turn can open a filter
//! while it takes the reverb back.
const std = @import("std");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const Macros = @This();

pub const count = 8;
/// For all of them together.
pub const most = 512;
/// The way of a knob.
pub const full = 1000;

/// One macro leads one setting. Where the macro begins, the setting is at `low`, and
/// where it ends, at `high`, both as shares of its way. If `low` is the higher one, it
/// goes backwards. `bend` says how: above zero most happens at the beginning, and
/// below at the end.
pub const Rein = struct {
    from: u32,
    macro: u8,
    to: u32,
    index: u16,
    low: f32 = 0,
    high: f32 = 1,
    bend: f32 = 0,
    pub fn at(r: *const Rein, share: f32) f32 {
        const x = std.math.clamp(share, 0, 1);
        return r.low + (r.high - r.low) * if (r.bend == 0) x else std.math.pow(f32, x, @exp2(-3 * r.bend));
    }
    /// Whether it is about the same setting.
    pub fn holds(r: *const Rein, to: u32, index: usize) bool {
        return r.to == to and r.index == index;
    }
};

/// Audio thread: how far the jack of each one has pushed it in the last block.
push: [count]f32 = @splat(0),

pub const params = blk: {
    var a: [2 * count]Module.Param = undefined;
    for (0..count) |k| {
        a[k] = .{ .name = std.fmt.comptimePrint("MACRO {d}", .{k + 1}), .max = full, .initial = 0, .digits = 1 };
        a[count + k] = .{ .name = std.fmt.comptimePrint("CV {d} AMT", .{k + 1}), .min = -100, .initial = 100 };
    }
    break :blk a;
};
pub const about: Module.Descriptor = .{
    .name = "Macros",
    .what = "Eight knobs for many",
    .words = "macro control rack link map assign performance",
    .in = &([1]Module.Port{.{ .name = "In", .type = .audio }} ++ blk: {
        var a: [count]Module.Port = undefined;
        for (&a, 1..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("CV {d}", .{i}), .type = .cv };
        break :blk a;
    }),
    .out = &.{.{ .name = "Out", .type = .audio }},
    .params = &params,
};

/// Audio thread: where a macro is, with its jack.
pub fn at(x: *const Macros, m: *const Module, k: usize) f32 {
    return std.math.clamp(m.heard(k) / full + x.push[k] * m.heard(count + k) * 0.01, 0, 1);
}
/// The sound goes through as it is. What comes in at the jacks counts from the next
/// block on.
pub fn process(x: *Macros, m: *Module, in: *const Module.Inputs, frames: usize, from: usize, to: usize) void {
    for (from..to) |i| m.out[0].audio.data[0][i] = in.sum(0, i);
    if (to != frames) return;
    for (&x.push, 1..) |*p, jack| {
        const v = if (in.count[jack] > 0) in.sum(jack, to - 1)[0] else 0;
        p.* = if (std.math.isFinite(v)) v else 0;
    }
}
