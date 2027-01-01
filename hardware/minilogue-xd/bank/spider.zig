//! Spider Silk. A short noise burst excites a tuned, lossy feedback loop.
//! A fractional return tap compensates for the loop filter's low-frequency lag.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Spider Silk",
    .params = .{ "Hold", "Bright", "Pick", "Felt", "Low cut", "Body" },
    .defaults = .{ 91, 58, 42, 20, 0, 15 },
    .shape = "Position",
    .shift = "Pick noise",
    .what = "A plucked string with a movable pickup, variable brightness and a soft body resonance.",
    .source = "src/protein/library.zig",
};

const capacity = 6000; // Includes the longest period at MIDI note 0.

const String = struct {
    cursor: usize = 0,
    filled: usize = 0,
    rng: u32 = 0xb9b129e7,
    impulse: f32 = 1,
    tone: f32 = 0,
    felt: f32 = 0,
    dc: f32 = 0,
    phase: f32 = 0,
    body: f32 = 1,
};

pub const Voice = struct {
    s: String = .{},
    delay: [capacity]i16 = undefined,

    pub fn trigger(v: *Voice) void {
        // Invalidating the taps leaves the old note's memory untouched.
        v.s = .{};
    }

    fn tap(v: *const Voice, frames: usize) f32 {
        if (frames > v.s.filled) return 0;
        const now = v.s.cursor;
        const at = if (now >= frames) now - frames else now + capacity - frames;
        return @as(f32, @floatFromInt(v.delay[at])) * (1.0 / 32768.0);
    }

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const hold = 0.9 + 0.099 * p[0];
        const cutoff = @max(500 + 13500 * p[1] * p[1], 2 * step * d.rate);
        const lag = (d.rate / 6.2831853) / cutoff;
        const alpha = 1 / (1 + lag);
        const period = @min(capacity - 1, 1 / @max(0.0001, step));
        const length = @max(1, period - lag);
        const index: usize = @intFromFloat(length);
        const frac = length - @as(f32, @floatFromInt(index));
        const pickup: usize = @intFromFloat(@max(1, period * (0.025 + 0.475 * p[6])));
        const pick_r = d.decay(1 + 29 * p[2] * p[2]);
        const body_r = d.decay(120 + 2000 * p[0] * p[0]);
        const low_cut = 0.0039 + 0.093 * p[4] * p[4];
        const s = &v.s;
        for (out) |*q| {
            const noise = d.noise(&s.rng);
            s.felt += 0.16 * (noise - s.felt);
            const hit = d.mix(noise, s.felt, p[3]) * s.impulse;
            s.impulse *= pick_r;
            const returning = d.mix(v.tap(index), v.tap(index + 1), frac);
            s.tone += alpha * (returning - s.tone);
            const wave = @max(-0.99, @min(0.99, 0.47 * hit + hold * s.tone));
            const string = wave - 0.54 * v.tap(pickup);
            v.delay[s.cursor] = @intFromFloat(wave * 32768.0);
            s.cursor = if (s.cursor + 1 == capacity) 0 else s.cursor + 1;
            s.filled = @min(capacity, s.filled + 1);

            const body = (1 - @abs(4 * s.phase - 2)) * s.body;
            s.phase = d.wrap(s.phase + step);
            s.body *= body_r;
            const y = 1.12 * string + p[5] * body * 0.38 + p[7] * hit * 0.22;
            s.dc += low_cut * (y - s.dc);
            q.* = d.q31(y - s.dc);
        }
    }
};

test "Spider Silk invalidates the previous string without clearing its delay on a trigger" {
    const testing = @import("std").testing;
    const params: [8]f32 = @splat(0.5);
    var v = Voice{};
    var clean = Voice{};
    var a: [64]i32 = undefined;
    var b: [64]i32 = undefined;
    for (0..100) |_| v.render(440 / d.rate, params, &a);
    try testing.expectEqual(capacity, v.s.filled);
    const tail = v.delay;
    v.trigger();
    try testing.expectEqualSlices(i16, &tail, &v.delay);
    // A moving tap can point into the previous note for almost a full period.
    for ([_]f32{ 20, 1660, 80, 8.18, 220 }) |freq| {
        for (0..24) |_| {
            v.render(freq / d.rate, params, &a);
            clean.render(freq / d.rate, params, &b);
            try testing.expectEqualSlices(i32, &a, &b);
        }
    }
}
