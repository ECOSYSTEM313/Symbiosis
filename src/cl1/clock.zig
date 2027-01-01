//! Positions are integer samples of the source file. Frames and MIDI ticks are
//! computed from them each time, never by adding up rounded hop sizes.
const std = @import("std");

/// Analysis frames per second.
pub const frame_rate = 100;

/// The source sample of 10 ms frame `m`: origin + round(m * rate / 100).
pub fn frameSample(origin: u64, m: u64, rate: u32) u64 {
    return origin + (m * rate + frame_rate / 2) / frame_rate;
}

/// A tempo that holds from `sample` until the next entry.
pub const Tempo = struct {
    sample: u64,
    /// Microseconds per quarter note; 500000 is 120 BPM.
    beat: u32,

    pub fn bpm(sample: u64, value: f64) !Tempo {
        if (!(value >= 4 and value <= 1000)) return error.Tempo;
        return .{ .sample = sample, .beat = @intFromFloat(@round(60e6 / value)) };
    }
};

pub const ticks_per_beat = 960;

/// `map` starts at sample zero and its samples ascend.
pub fn check(map: []const Tempo) !void {
    if (map.len == 0 or map[0].sample != 0) return error.Tempo;
    for (map, 0..) |t, i| if (t.beat == 0 or t.beat > 0xffffff or (i > 0 and t.sample <= map[i - 1].sample)) return error.Tempo;
}

/// The nearest MIDI tick to `sample`. Whole tempo segments are summed before
/// the one rounding.
pub fn tick(map: []const Tempo, rate: u32, sample: u64) u64 {
    var total: f64 = 0;
    for (map, 0..) |t, i| {
        if (t.sample >= sample) break;
        const end = if (i + 1 < map.len) @min(map[i + 1].sample, sample) else sample;
        total += @as(f64, @floatFromInt(end - t.sample)) * (1e6 * ticks_per_beat) / (@as(f64, @floatFromInt(rate)) * @as(f64, @floatFromInt(t.beat)));
    }
    return @intFromFloat(@round(total));
}

const T = std.testing;

test "frames do not drift and ticks follow the tempo map" {
    // 44.1 kHz has 441 samples a frame; 22.05 kHz alternates.
    try T.expectEqual(@as(u64, 441_000_007), frameSample(7, 1_000_000, 44100));
    try T.expectEqual(@as(u64, 221), frameSample(0, 1, 22050));
    try T.expectEqual(@as(u64, 441), frameSample(0, 2, 22050));
    const map = [_]Tempo{ try .bpm(0, 120), try .bpm(48000, 60) };
    try check(&map);
    try T.expectEqual(@as(u64, 960), tick(&map, 48000, 24000));
    try T.expectEqual(@as(u64, 1920), tick(&map, 48000, 48000));
    try T.expectEqual(@as(u64, 2880), tick(&map, 48000, 96000));
    try T.expectError(error.Tempo, check(&.{.{ .sample = 1, .beat = 500000 }}));
    try T.expectError(error.Tempo, Tempo.bpm(0, 0));
}
