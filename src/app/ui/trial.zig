//! Lets something be heard for a moment while it is written: a note of the score, or a
//! chord. It ends by itself, for a click or a letter has no end of its own.
const std = @import("std");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Trial = @This();

pub const most = 16;

keys: [most]u7 = undefined,
count: usize = 0,
until: u64 = 0,

pub fn play(t: *Trial, s: *Session, keys: []const u7, velocity: u7) void {
    t.hold(s, keys, velocity, 0.45);
}
/// For so many seconds.
pub fn hold(t: *Trial, s: *Session, keys: []const u7, velocity: u7, long: f64) void {
    t.end(s);
    const now = Midi.now();
    for (keys[0..@min(keys.len, most)]) |k| {
        if (std.mem.findScalar(u7, t.keys[0..t.count], k) != null) continue;
        t.keys[t.count] = k;
        t.count += 1;
        _ = s.engine.typed.push(.{ .time = now, .on = true, .pitch = k, .velocity = velocity, .trial = true });
    }
    t.until = now + @as(u64, @intFromFloat(long * Midi.second()));
}
pub fn end(t: *Trial, s: *Session) void {
    for (t.keys[0..t.count]) |k| _ = s.engine.typed.push(.{ .time = Midi.now(), .on = false, .pitch = k, .velocity = 0, .trial = true });
    t.count = 0;
}
pub fn tick(t: *Trial, s: *Session) void {
    if (t.count > 0 and Midi.now() >= t.until) t.end(s);
}
