//! How the clock of another computer stands to ours. Nobody sets a clock. Both count
//! nanoseconds from a moment of their own, and a question with its answer tells the
//! difference, except for what the way there and the way back do not have in common.
const std = @import("std");
const Clock = @This();
const ms = std.time.ns_per_ms;
/// Two crystals may drift apart by this share, and we follow no faster than that.
const drift = 100e-6;
const slew = 500e-6;
const Sample = struct { at: u64, offset: i64, trip: u64 };

samples: [32]Sample = undefined,
count: usize = 0,
next: usize = 0,
/// Theirs less ours, and when that was worked out.
offset: f64 = 0,
at: u64 = 0,
/// The shortest way there and back that counts now.
trip: u64 = 0,

pub fn ready(c: *const Clock) bool {
    return c.count >= 4;
}
/// We asked at `t0` and heard the answer at `t3`. They heard it at `t1` and answered at
/// `t2`, by their clock.
pub fn add(c: *Clock, t0: u64, t1: u64, t2: u64, t3: u64) void {
    if (t3 < t0 or t2 < t1 or t3 - t0 > 500 * ms) return;
    const trip = (t3 - t0) -| (t2 - t1);
    const twice = @as(i128, t1) - t0 + t2 - t3;
    c.samples[c.next] = .{ .at = t3, .offset = std.math.cast(i64, @divFloor(twice, 2)) orelse return, .trip = trip };
    c.next = (c.next + 1) % c.samples.len;
    c.count = @min(c.count + 1, c.samples.len);
    // The quickest answer has the least room for an error, but an old one has drifted.
    var best = c.samples[0];
    for (c.samples[1..c.count]) |x| if (doubt(&x, t3) < doubt(&best, t3)) {
        best = x;
    };
    c.trip = best.trip;
    const to: f64 = @floatFromInt(best.offset);
    const passed: f64 = @floatFromInt(t3 -| c.at);
    c.at = t3;
    // At first, and after somebody has slept, it jumps. Else the song would hear it.
    c.offset = if (!c.ready() or @abs(to - c.offset) > 5 * ms) to else c.offset + std.math.clamp(to - c.offset, -slew * passed, slew * passed);
}
fn doubt(x: *const Sample, now: u64) f64 {
    return @as(f64, @floatFromInt(x.trip)) / 2 + drift * @as(f64, @floatFromInt(now -| x.at));
}
/// One of their moments, by our clock.
pub fn ours(c: *const Clock, theirs: u64) u64 {
    const x = @as(i128, theirs) - @as(i128, @intFromFloat(@round(c.offset)));
    return @intCast(std.math.clamp(x, 0, std.math.maxInt(u64)));
}
