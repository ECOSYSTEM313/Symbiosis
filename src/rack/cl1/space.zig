//! Stereo send for the six-voice bus. One caller-owned delay line, no
//! added latency on the dry path. Reset invalidates history in O(1).
const std = @import("std");
pub const Space = struct {
    // 1.5 seconds at 192 kHz. The right tap is a quarter beat earlier.
    const capacity = 288004;
    memory: [capacity]f32 = undefined,
    pos: usize = 0,
    valid: usize = 0,
    phase: f64 = 0,
    level: f32 = 0,
    chorus: f32 = 0,
    echo: f32 = 0,
    lag: f32 = 0,
    filtered: f32 = 0,

    pub fn reset(s: *Space) void {
        s.valid = 0;
        s.pos = 0;
        s.phase = 0;
        s.lag = 0;
        s.filtered = 0;
        s.level = 0;
    }
    pub fn set(s: *Space, width: f32, echo: f32) void {
        s.chorus = if (std.math.isFinite(width)) std.math.clamp(width, 0, 1) else 0;
        s.echo = if (std.math.isFinite(echo)) std.math.clamp(echo, 0, 1) else 0;
    }
    fn read(s: *const Space, delay: f32) f32 {
        const d: usize = @intFromFloat(delay);
        const u = delay - @as(f32, @floatFromInt(d));
        if (d > s.valid) return 0;
        const i = (s.pos + capacity - d) % capacity;
        const a = s.memory[i];
        const b = if (d == s.valid) 0 else s.memory[if (i == 0) capacity - 1 else i - 1];
        return a + u * (b - a);
    }
    /// Left contains mono input on entry. The two slices must be disjoint.
    pub fn process(s: *Space, left: []f32, right: []f32, sr: u32, bpm: f64) void {
        std.debug.assert(left.len == right.len and sr >= 32000 and sr <= 192000);
        const rate: f32 = @floatFromInt(sr);
        const tempo: f32 = if (std.math.isFinite(bpm)) @floatCast(std.math.clamp(bpm, 30, 300)) else 120;
        const lag = rate * 45 / tempo;
        if (s.lag == 0) s.lag = lag;
        for (left, right) |*l, *r| {
            const dry = l.*;
            s.lag += std.math.clamp(lag - s.lag, -0.25, 0.25);
            s.level += (s.echo - s.level) * (180 / rate);
            const slow: f32 = @floatCast(@sin(s.phase * 2 * std.math.pi));
            s.phase += 0.31 / @as(f64, rate);
            s.phase -= @floor(s.phase);
            const a = s.read(rate * (0.012 + 0.003 * slow));
            const b = s.read(rate * (0.016 - 0.003 * slow));
            const dl = s.read(s.lag);
            const dr = s.read(s.lag * (2.0 / 3.0));
            s.filtered += 0.32 * (dl - s.filtered);
            s.memory[s.pos] = dry + 0.46 * s.level * s.filtered;
            s.valid = @min(capacity, s.valid + 1);
            s.pos = (s.pos + 1) % capacity;
            const ch = 0.38 * s.chorus;
            const e = 0.45 * s.level;
            const gain = 1 / (1 + ch + e);
            l.* = std.math.clamp(gain * (dry + ch * a + e * dl), -0.98, 0.98);
            r.* = std.math.clamp(gain * (dry + ch * b + e * dr), -0.98, 0.98);
        }
    }
};
test "stereo dry bypass, offset taps and reset" {
    const t = std.testing;
    const s = try t.allocator.create(Space);
    defer t.allocator.destroy(s);
    s.* = .{};
    var x = [_]f32{ 0.6, 0, -0.3 };
    const ref = x;
    var y: [3]f32 = undefined;
    s.process(&x, &y, 48000, 120);
    try t.expectEqualSlices(f32, &ref, &x);
    try t.expectEqualSlices(f32, &ref, &y);
    s.reset();
    s.set(0, 1);
    var l: [19000]f32 = @splat(0);
    var r: [19000]f32 = undefined;
    l[0] = 1;
    s.process(&l, &r, 48000, 120);
    try t.expect(r[12000] > 0.2 and l[18000] > 0.2 and l[12000] == 0);
    s.reset();
    @memset(&l, 0);
    s.process(&l, &r, 48000, 120);
    for (l, r) |a, b| try t.expect(a == 0 and b == 0);
}
