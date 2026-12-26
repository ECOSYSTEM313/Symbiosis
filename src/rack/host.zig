//! What another program gives to the rack that plays inside of it, for one buffer: where
//! its song is, the sound that goes in, and the knobs that it turns. Only the audio
//! thread is here.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Plan = @import("patch.zig").Plan;
const Tempo = @import("tempo.zig");
const Host = @This();

/// A knob goes to a share of its way with this frame of the buffer.
pub const Turn = struct { frame: u32, id: u32, index: u16, share: f32 };
/// A knob that the host has turned a moment ago. It is held between two whole values for
/// as long as that goes on.
const Held = struct { id: u32, index: u16, share: f32, left: u32 };

playing: bool = false,
/// In ticks. Before the beginning of the song it is below zero.
position: f64 = 0,
tempo: f64 = 120,
/// The channels that go in. Those behind `count` are silent.
input: [sig.inputs][*]const f32 = undefined,
count: usize = 0,
/// In the order of their frames.
turns: []const Turn = &.{},
held: [256]Held = undefined,
holds: usize = 0,

/// Whether anything comes that could be heard.
pub fn loud(h: *const Host, frames: usize) bool {
    if (h.turns.len > 0) return true;
    for (h.input[0..h.count]) |c| for (c[0..frames]) |x| if (@abs(x) > 0.000001) return true;
    return false;
}
/// The sound for one block, which begins with this frame of the buffer.
pub fn read(h: *const Host, room: *[sig.inputs][sig.block]f32, from: usize, frames: usize) ?sig.Input {
    for (room[0..h.count], h.input[0..h.count]) |*to, x| for (to[0..frames], x[from..][0..frames]) |*y, v| {
        y.* = if (std.math.isFinite(v)) v else 0;
    };
    return .{ .count = h.count, .data = room, .bare = true };
}
/// Turns the knobs whose time has come by the end of this block.
pub fn turn(h: *Host, p: *Plan, end: usize, frames: usize, rate: f64) void {
    while (h.turns.len > 0 and h.turns[0].frame < end) : (h.turns = h.turns[1..]) {
        const t = &h.turns[0];
        const m = p.moduleOf(t.id) orelse continue;
        if (t.index >= m.params.len) continue;
        // A hand in the window is stronger.
        if (m.rides[t.index].hand.load(.acquire) == .holds) continue;
        // The knob itself goes to the nearest whole value.
        m.set(t.index, @intFromFloat(@round(m.valueAt(t.index, t.share))));
        // Whoever has let go of it does not mind the host any more.
        m.yield(t.index);
        const x = for (h.held[0..h.holds]) |*x| {
            if (x.id == t.id and x.index == t.index) break x;
        } else blk: {
            if (h.holds == h.held.len) continue;
            h.holds += 1;
            break :blk &h.held[h.holds - 1];
        };
        x.* = .{ .id = t.id, .index = t.index, .share = t.share, .left = @intFromFloat(rate) };
    }
    var k: usize = 0;
    while (k < h.holds) {
        const x = &h.held[k];
        const m = p.moduleOf(x.id);
        // Somebody has turned it in the window since.
        const gone = if (m) |y| y.get(x.index) != @as(i32, @intFromFloat(@round(y.valueAt(x.index, x.share)))) else true;
        if (gone or x.left < frames) {
            h.holds -= 1;
            x.* = h.held[h.holds];
            continue;
        }
        x.left -= @intCast(frames);
        // The next block is the one that will play.
        m.?.ride(x.index, x.share, p.block + 1, 0);
        k += 1;
    }
}
/// The tempo that a host may have. Ours has other limits.
pub fn pace(h: *const Host) f64 {
    return if (std.math.isFinite(h.tempo)) std.math.clamp(h.tempo, 5, 1000) else 120;
}
