//! Optional wall-clock estimates relative to the time available for audio.
//! One writer per node, independent of the global callback load meter.
const std = @import("std");
const Atomic = @import("wide").Value;
extern fn clock_gettime_nsec_np(clock: c_int) u64;

pub fn now() u64 {
    return clock_gettime_nsec_np(8);
}

/// Even generations are off. Enabling starts fresh even when a callback
/// that started before disabling is still in flight.
pub const Switch = struct {
    generation: Atomic(u32) = .init(0),
    asleep: Atomic(bool) = .init(false),

    /// Editor thread only.
    pub fn toggle(s: *Switch) bool {
        const value = s.generation.load(.monotonic) +% 1;
        s.generation.store(value, .monotonic);
        return value & 1 == 1;
    }

    pub fn active(s: *const Switch) u32 {
        const value = s.generation.load(.monotonic);
        return if (value & 1 == 0) 0 else value;
    }

    /// Audio thread, once per callback. No clock reads while disabled.
    pub fn begin(s: *Switch, rests: bool) u32 {
        const stamp = s.active();
        if (stamp != 0) s.asleep.store(rests, .monotonic);
        return stamp;
    }
};

pub const Meter = struct {
    /// Tag and percentage travel together. This estimate has no dependent
    /// graph data and needs no synchronization with other devices.
    value: Atomic(u64) = .init(0),

    pub fn read(m: *const Meter, stamp: u32) ?f32 {
        const raw = m.value.load(.monotonic);
        if (stamp == 0 or raw >> 32 != stamp) return null;
        return @bitCast(@as(u32, @truncate(raw)));
    }

    pub fn publish(m: *Meter, stamp: u32, ns: u64, frames: usize, rate: f64) void {
        const percent: f32 = @floatCast(@as(f64, @floatFromInt(ns)) * rate / (1e7 * @as(f64, @floatFromInt(frames))));
        const average = if (m.read(stamp)) |old| old + (percent - old) * 0.125 else percent;
        m.value.store((@as(u64, stamp) << 32) | @as(u32, @bitCast(average)), .monotonic);
    }
};

test "Rack load is relative to frame budget and starts a fresh average after toggling" {
    var s = Switch{};
    var m = Meter{};
    try std.testing.expectEqual(0, s.begin(false));
    try std.testing.expect(s.toggle());
    const stamp = s.begin(false);
    try std.testing.expect(m.read(stamp) == null);
    m.publish(stamp, 250000, 48, 48000);
    try std.testing.expectEqual(25, m.read(stamp).?);
    m.publish(stamp, 500000, 48, 96000);
    try std.testing.expectEqual(34.375, m.read(stamp).?);
    _ = s.begin(true);
    try std.testing.expect(s.asleep.load(.monotonic));
    try std.testing.expect(!s.toggle());
    try std.testing.expect(m.read(s.active()) == null);
    try std.testing.expect(s.toggle());
    m.publish(stamp, 1000, 48, 48000);
    const fresh = s.begin(false);
    try std.testing.expect(m.read(fresh) == null);
    m.publish(fresh, 50000, 1, 48000);
    try std.testing.expectEqual(240, m.read(fresh).?);
}
