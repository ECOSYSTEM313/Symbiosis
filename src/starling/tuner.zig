//! Monophonic tuner. Compare periods over a fixed snapshot, spreading the
//! search across incoming samples so a low B never stalls an audio block.
const std = @import("std");
const tone = @import("tone.zig");
const Tuner = @This();
const longest = 2048;
const room = 2 * longest + 512;
const per_sample = 5;
const minimum = 16;
const maximum = 4200;

lower: tone.Lower,
speed: f32,
first: usize,
last: usize,
hop: usize,
width: usize,
dc_rate: f32,
dc: f32 = 0,
wide: [2 * tone.Lower.longest]f32 = @splat(0),
next: usize = 0,
skip: usize = 0,
past: [2 * room]f32 = @splat(0),
at: usize = 0,
anchor: usize = 0,
lag: usize = 0,
clock: usize = 0,
likes: [longest + 2]f32 = undefined,
level: f32 = 0,
hz: f32 = 0,
candidate: f32 = 0,

pub fn init(rate: f32) Tuner {
    const lower = tone.Lower.init(tone.factorOf(rate, 16000));
    const speed = rate / @as(f32, @floatFromInt(lower.factor));
    return .{
        .lower = lower,
        .speed = speed,
        .first = @max(2, @as(usize, @intFromFloat(@floor(speed / maximum)))),
        .last = @min(longest, @as(usize, @intFromFloat(@ceil(speed / minimum)))),
        .hop = @max(1, @as(usize, @intFromFloat(@round(speed * 0.025)))),
        .width = @max(1, @as(usize, @intFromFloat(speed * 0.016))),
        .dc_rate = 1 - @exp(-std.math.tau * 8 / speed),
    };
}
pub fn clear(t: *Tuner) void {
    @memset(&t.wide, 0);
    @memset(&t.past, 0);
    t.dc = 0;
    t.lag = 0;
    t.clock = 0;
    t.level = 0;
    t.hz = 0;
    t.candidate = 0;
}
/// Returns true when the reading changes. Zero Hz means no reliable pitch.
pub fn push(t: *Tuner, sample: f32, threshold: f32) bool {
    const n = t.lower.length();
    const x = if (std.math.isFinite(sample)) std.math.clamp(sample, -16, 16) else 0;
    t.wide[t.next] = x;
    t.wide[t.next + n] = x;
    t.next = (t.next + 1) % n;
    t.skip += 1;
    if (t.skip < t.lower.factor) return false;
    t.skip = 0;
    const mono = t.lower.at(t.wide[t.next..]);
    t.dc += t.dc_rate * (mono - t.dc);
    const y = mono - t.dc;
    t.past[t.at] = y;
    t.past[t.at + room] = y;
    t.at = (t.at + 1) % room;
    t.clock += 1;
    if (t.clock >= t.hop) {
        t.clock = 0;
        t.anchor = t.at + room;
        const now = t.past[t.anchor - t.width .. t.anchor];
        t.level = @sqrt(tone.dot(now, now) / @as(f32, @floatFromInt(t.width)));
        if (t.level < threshold) {
            t.lag = 0;
            t.hz = 0;
            t.candidate = 0;
            return true;
        }
        t.lag = t.first - 1;
    }
    if (t.lag == 0) return false;
    for (0..per_sample) |_| {
        const lag = t.lag;
        const width = @max(t.width, lag);
        const a = t.past[t.anchor - width .. t.anchor];
        const b = t.past[t.anchor - width - lag .. t.anchor - lag];
        const power = tone.dot(a, a) + tone.dot(b, b);
        t.likes[lag] = if (power > 1e-12) 2 * tone.dot(a, b) / power else 0;
        t.lag += 1;
        if (lag == t.last + 1) {
            t.lag = 0;
            const f = t.frequency();
            // Two agreeing readings to acquire a new note. Smooth only
            // small movements, so changes of string settle quickly.
            if (f == 0) {
                t.hz = 0;
            } else if (@abs(t.hz - f) < f * 0.01) {
                t.hz += 0.45 * (f - t.hz);
            } else {
                t.hz = if (@abs(t.candidate - f) < f * 0.018) f else 0;
            }
            t.candidate = f;
            return true;
        }
    }
    return false;
}
fn peak(t: *const Tuner, i: usize) bool {
    return t.likes[i] >= t.likes[i - 1] and t.likes[i] > t.likes[i + 1];
}
fn top(t: *const Tuner, i: usize) [2]f32 {
    const d, const h = tone.top(t.likes[i - 1], t.likes[i], t.likes[i + 1]);
    return .{ @as(f32, @floatFromInt(i)) + d, h };
}
fn frequency(t: *const Tuner) f32 {
    var best: f32 = 0;
    for (t.first..t.last + 1) |i| if (t.peak(i)) {
        best = @max(best, t.top(i)[1]);
    };
    if (best < 0.85) return 0;
    // Take the earliest strong peak, then measure across multiple cycles
    // to resolve fractions of a cent at the high end of the range.
    var separated = false;
    for (t.first..t.last + 1) |i| {
        // A nearly flat stretch of a pulse can look like a short period.
        // First leave the zero-lag peak. Ringing near a sharp edge may
        // split the next peak, so use the highest point in its lobe.
        if (t.likes[i - 1] < 0.45) separated = true;
        if (!separated or !t.peak(i)) continue;
        var period, var score = t.top(i);
        if (score < 0.92 * best) continue;
        for (i + 1..t.last + 1) |k| {
            if (t.likes[k] < 0.65) break;
            if (!t.peak(k)) continue;
            const d, const h = t.top(k);
            if (h > score) {
                period = d;
                score = h;
            }
        }
        var cycles: f32 = 2;
        while (cycles * period < @as(f32, @floatFromInt(t.last -| 2))) : (cycles += 1) {
            const j: usize = @intFromFloat(@round(cycles * period));
            var p = j;
            if (t.likes[j - 1] > t.likes[p]) p = j - 1;
            if (t.likes[j + 1] > t.likes[p]) p = j + 1;
            if (!t.peak(p)) break;
            const lag, const h = t.top(p);
            if (h < 0.84 * best) break;
            period = lag / cycles;
        }
        const hz = t.speed / period;
        return if (hz >= minimum - 0.01 and hz <= maximum + 1) hz else 0;
    }
    return 0;
}

test "tuner follows bass, open strings and oscillators across sample rates" {
    for ([_]f32{ 44100, 48000, 96000, 192000 }) |rate| {
        var t = init(rate);
        for ([_]f32{ 16.3516, 27.5, 30.8677, 41.2034, 82.4069, 110, 146.8324, 196, 246.9417, 329.6276, 432, 440, 997.3, 2093, 3520, 4186 }) |hz| {
            for (0..@as(usize, @intFromFloat(rate * 0.3))) |i| {
                const phase = std.math.tau * hz * @as(f32, @floatFromInt(i)) / rate;
                _ = t.push(0.35 * @sin(phase), 0.001);
            }
            errdefer std.debug.print("rate {d}, tone {d}, measured {d}\n", .{ rate, hz, t.hz });
            try std.testing.expect(@abs(1200 * @log2(t.hz / hz)) < 1);
        }
    }
}
test "tuner rejects silence, noise and low levels, and finds a plucked fundamental under its harmonics" {
    var t = init(48000);
    for (0..24000) |i| {
        const time = @as(f32, @floatFromInt(i)) / 48000;
        const a = std.math.tau * 61.74 * time;
        _ = t.push((0.13 * @sin(a) + 0.5 * @sin(2 * a) + 0.23 * @sin(3 * a)) * @exp(-2 * time), 0.001);
    }
    try std.testing.expect(@abs(1200 * @log2(t.hz / 61.74)) < 1);
    for (0..4800) |_| _ = t.push(0, 0.001);
    try std.testing.expectEqual(0, t.hz);
    var seed: u32 = 1;
    for (0..16000) |_| {
        seed = seed *% 1664525 +% 1013904223;
        _ = t.push(@as(f32, @floatFromInt(seed >> 16)) / 65536 - 0.5, 0.001);
        try std.testing.expectEqual(0, t.hz);
    }
    t.clear();
    for (0..12000) |i| _ = t.push(0.0001 * @sin(0.11 * @as(f32, @floatFromInt(i))), 0.001);
    try std.testing.expectEqual(0, t.hz);
}

test "tuner tracks modular oscillator shapes, a tuning sweep and changes of octave" {
    var t = init(48000);
    for ([_]f32{ 55.0, 110.0, 220, 261.6256, 440, 880, 1760, 82.41, 32.70 }) |hz| {
        for (0..3) |shape| {
            for (0..12000) |i| {
                const phase = @mod(hz * @as(f32, @floatFromInt(i)) / 48000, 1);
                const wave: f32 = switch (shape) {
                    0 => 2 * phase - 1,
                    1 => if (phase < 0.35) 1 else -1,
                    else => 4 * @abs(phase - 0.5) - 1,
                };
                _ = t.push(0.1 + 0.6 * wave, 0.001);
            }
            errdefer std.debug.print("shape {d}, tone {d}, measured {d}\n", .{ shape, hz, t.hz });
            try std.testing.expect(@abs(1200 * @log2(t.hz / hz)) < 2);
        }
    }
    for (0..20) |k| {
        const hz = 420 + 2 * @as(f32, @floatFromInt(k));
        for (0..10000) |i| _ = t.push(@sin(std.math.tau * hz * @as(f32, @floatFromInt(i)) / 48000), 0.001);
        try std.testing.expect(@abs(1200 * @log2(t.hz / hz)) < 1);
    }
}
