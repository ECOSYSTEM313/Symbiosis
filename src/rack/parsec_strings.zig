//! MegaParsec's Modal Brigade and Karplus-Strong bodies share the same
//! stereo delay storage. The parent slot supplies its envelope and pan.
//! No sample in the delay lines is read before the current note writes it.
const std = @import("std");
const tau: f32 = std.math.tau;
const size = 8192;
const mask = size - 1;
const limit: f32 = size - 2;
pub const exciters = [_][]const u8{ "Impulse", "Noise", "S&H", "Sine", "Triangle", "Saw", "Square", "Bowed" };

pub const Params = struct {
    rate: f32,
    hz: f32,
    ks: bool = false,
    exciter: u8 = 1,
    invert: bool = false,
    feedback: f32 = 0.86,
    damping: f32 = 0.35,
    tone: f32 = 0.65,
    level: f32 = 0.28,
    drone: f32 = 0.35,
    drift: f32 = 0,
    drive: f32 = 0.2,
    noise: f32 = 0.02,
    clock: f32 = 0.01,
    spread: f32 = 0,
    wet: f32 = 0.9,
    env: f32 = 1,
    velocity: f32 = 1,
    /// Additional excitation from outside the slot, already gain-scaled.
    input: f32 = 0,
    /// KS uses damping = 1 - brightness and feedback up to 0.9999.
    position: f32 = 0.3,
    stiffness: f32 = 0,
    morph: f32 = 0,
};

inline fn unit(v: f32) f32 {
    return @min(1, @max(0, v));
}
inline fn bounded(v: f32) f32 {
    return @min(1, @max(-1, v));
}
inline fn saturate(v: f32) f32 {
    const x = @min(3, @max(-3, v));
    return x * (27 + x * x) / (27 + 9 * x * x);
}

const Ear = struct {
    delay: f32 = 1,
    target: f32 = 1,
    all_x: f32 = 0,
    all_y: f32 = 0,
    low: f32 = 0,
    dc: f32 = 0,
};

const State = struct {
    write: usize = 0,
    valid: usize = 0,
    seed: u32 = 1,
    phase: f32 = 0,
    drift: f32 = 0,
    clock: f32 = 0,
    held: f32 = 0,
    holding: u32 = 0,
    burst: u32 = 0,
    inv_burst: f32 = 0,
    comb: usize = 1,
    input_a: f32 = 0,
    feedback_a: f32 = 0,
    dc_a: f32 = 0,
    glide: f32 = 0,
    pre: f32 = 0,
    pre2: f32 = 0,
    ears: [2]Ear = @splat(.{}),
    stereo: bool = false,
    ks: bool = false,
    divider: u8 = 0,
    cycle: u8 = 0,
    sum: f32 = 0,
    start: [2]f32 = @splat(0),
    end: [2]f32 = @splat(0),

    fn noise(s: *State) f32 {
        s.seed = s.seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(@as(i32, @bitCast(s.seed)))) * (1.0 / 2147483648.0);
    }

    // Compensate the actual phase delays of the feedback low-pass and
    // stiffness all-pass at the played pitch. Both vary with timbre.
    fn tune(s: *State, p: Params, rate: f32, hz: f32) void {
        const tone = unit(p.tone);
        const bright = 1 - unit(p.damping);
        s.input_a = 1 - @exp(-tau * (80 / rate + tone * tone * (0.42 - 80 / rate)));
        s.feedback_a = if (p.ks) @max(0.005, bright) else 1 - @exp(-tau * (80 / rate + bright * bright * (0.4 - 80 / rate)));
        s.dc_a = 1 - @exp(-tau * 8 / rate);
        s.glide = 1 - @exp(-120 / rate);
        const w = tau * hz / rate;
        const sine = @sin(w);
        const cosine = @cos(w);
        const a = 1 - s.feedback_a;
        var lag = std.math.atan2(a * sine, 1 - a * cosine) / w;
        if (p.ks) {
            const g = @min(0.95, @max(-0.95, p.stiffness));
            lag += 1 + 2 * std.math.atan2(g * sine, 1 - g * cosine) / w;
        }
        const drift = if (p.drift > 0) 0.018 * unit(p.drift) * @sin(tau * s.drift) else 0;
        const period = rate / hz * @exp2(-drift / 12);
        const detune = @exp2(unit(p.spread) * (4.0 / 1200.0));
        s.ears[0].target = @min(limit, @max(1, period * detune - lag));
        s.ears[1].target = @min(limit, @max(1, period / detune - lag));
        if (s.valid == 0) {
            for (&s.ears) |*ear| ear.delay = ear.target;
            const length = if (p.ks) @max(2, @min(limit, @floor(period))) else @max(1, @round(rate * 0.006));
            s.burst = @intFromFloat(length);
            s.inv_burst = 1 / length;
            s.comb = @intFromFloat(@max(1, @floor(length * @min(0.95, @max(0.05, p.position)))));
        }
        s.stereo = s.stereo or detune > 1;
        s.drift += (0.021 * 16) / rate;
        s.drift -= @floor(s.drift);
    }

    fn excite(s: *State, p: Params, inc: f32) f32 {
        const env = unit(p.env);
        const burst = @as(f32, @floatFromInt(s.burst)) * s.inv_burst;
        s.burst -|= 1;
        const sustain = @max(burst, unit(p.drone) * env);
        s.phase += inc;
        s.phase -= @floor(s.phase);
        const wave = switch (p.exciter) {
            0 => s.noise() * burst,
            1 => s.noise() * sustain,
            2 => blk: {
                if (s.holding == 0) {
                    s.held = s.noise();
                    s.holding = @intFromFloat(@round(@min(48000, 2 / inc)));
                }
                s.holding -|= 1;
                break :blk s.held * sustain;
            },
            3 => @sin(tau * s.phase) * env,
            4 => (4 * @abs(s.phase - 0.5) - 1) * env,
            5 => (2 * s.phase - 1) * env,
            6 => if (s.phase < 0.5) env else -env,
            7 => saturate((@sin(tau * s.phase) + 0.18 * s.noise()) * (2 + 5 * unit(p.drone))) * env,
            else => 0,
        };
        return wave * unit(p.level) * unit(p.velocity);
    }
};

pub const Tone = struct {
    state: State = .{},
    rings: [2][size]f32 = undefined,

    /// O(1) even after a long ringing note. Initial filling of a pluck is
    /// spread over its first period rather than running a loop on note-on.
    pub fn reset(self: *Tone, seed: u32) void {
        self.state = .{ .seed = seed };
    }

    pub fn tick(self: *Tone, p: Params) [2]f32 {
        const s = &self.state;
        const rate = @min(384000, @max(8000, p.rate));
        const hz = @min(0.45 * rate, @max(8, p.hz));
        if (s.divider == 0 or p.ks != s.ks) {
            if (s.divider != 0) self.reset(s.seed);
            s.ks = p.ks;
            // Only very low notes at high device rates need a slower
            // internal clock. Keep the factor fixed until the next attack.
            s.divider = @intFromFloat(@ceil(rate / (hz * (0.9 * limit))));
        }
        const input = if (std.math.isFinite(p.input)) bounded(p.input) else 0;
        if (s.divider == 1) return self.step(p, rate, hz, input);
        const divider: f32 = @floatFromInt(s.divider);
        s.sum += input;
        s.cycle += 1;
        if (s.cycle == s.divider) {
            s.cycle = 0;
            s.start = s.end;
            s.end = self.step(p, rate / divider, @min(hz, rate * 0.45 / divider), s.sum / divider);
            s.sum = 0;
        }
        const f = @as(f32, @floatFromInt(s.cycle)) / divider;
        return .{ s.start[0] + f * (s.end[0] - s.start[0]), s.start[1] + f * (s.end[1] - s.start[1]) };
    }

    inline fn past(self: *const Tone, ch: usize, n: usize) f32 {
        if (n > self.state.valid) return 0;
        return self.rings[ch][(self.state.write -% n) & mask];
    }
    fn step(self: *Tone, p: Params, rate: f32, hz: f32, input: f32) [2]f32 {
        const s = &self.state;
        if ((s.write & 15) == 0) s.tune(p, rate, hz);
        const plucking = p.ks and s.burst != 0;
        var dry: f32 = input;
        var drive: f32 = 0;
        if (p.ks) {
            if (plucking) {
                const glitch: f32 = if ((s.write & 2) == 0) -1 else 1;
                const rnd = s.noise();
                const shape = rnd + unit(p.morph) * (glitch - rnd) - 0.5 * self.past(0, s.comb);
                dry += shape * unit(p.velocity) * unit(p.level);
                s.burst -= 1;
            }
        } else {
            dry += s.excite(p, hz / rate);
            s.pre += s.input_a * (dry - s.pre);
            s.pre2 += s.input_a * (s.pre - s.pre2);
            s.clock += hz / rate * @min(96, @max(16, s.ears[0].delay));
            s.clock -= @floor(s.clock);
            drive = s.pre2 * (1 + 10 * unit(p.drive));
            if (p.noise > 0) drive += s.noise() * 0.0015 * unit(p.noise);
            if (p.clock > 0) drive += @sin(tau * s.clock) * 0.0008 * unit(p.clock);
        }
        const fb = @min(if (p.ks) @as(f32, 0.9999) else 0.995, unit(p.feedback));
        const wet = unit(p.wet);
        var out: [2]f32 = undefined;
        for (0..if (s.stereo) @as(usize, 2) else 1) |ch| {
            const e = &s.ears[ch];
            e.delay += s.glide * (e.target - e.delay);
            const n: usize = @intFromFloat(e.delay);
            const frac = e.delay - @as(f32, @floatFromInt(n));
            const a = self.past(ch, n);
            var sample = a + frac * (self.past(ch, n + 1) - a);
            if (p.ks) {
                const g = @min(0.95, @max(-0.95, p.stiffness));
                const y = e.all_x + g * (e.all_y - sample);
                e.all_x = sample;
                e.all_y = y;
                sample = y;
            }
            e.low += s.feedback_a * (sample - e.low);
            // Drive the input stage into the loop limiter. Keeping its
            // small-signal feedback gain below unity lets a strike decay
            // naturally even with the drive turned up.
            const write = if (p.ks)
                bounded(dry + (if (plucking) 0 else e.low * fb))
            else
                saturate(drive + (if (p.invert) -fb else fb) * e.low);
            self.rings[ch][s.write] = write;
            const body = if (p.ks) write else e.low;
            e.dc += s.dc_a * (body - e.dc);
            out[ch] = if (p.ks) body - e.dc else (body - e.dc) * wet + 0.45 * dry * (1 - wet);
        }
        if (!s.stereo) {
            self.rings[1][s.write] = self.rings[0][s.write];
            s.ears[1] = s.ears[0];
            out[1] = out[0];
        }
        s.valid = @min(size, s.valid + 1);
        s.write = (s.write + 1) & mask;
        return out;
    }
};

test "MegaParsec strings track a fractional period on both sides of concert A" {
    var t = Tone{};
    var out: [4096]f32 = undefined;
    for ([_]bool{ false, true }) |ks| {
        for ([_]f32{ 44100, 48000, 96000 }) |rate| {
            for ([_]f32{ 110, 440, 673 }) |hz| {
                t.reset(713);
                const p = Params{ .ks = ks, .hz = hz, .rate = rate, .exciter = 0, .level = 0.4, .wet = 1, .feedback = 0.99, .noise = 0, .clock = 0, .stiffness = 0.45, .damping = 0.4 };
                for (0..3000) |_| _ = t.tick(p);
                for (&out) |*v| v.* = t.tick(p)[0];
                const wanted: usize = @intFromFloat(@round(rate / hz));
                var best: usize = 0;
                var top: f64 = 0;
                for (wanted - 4..wanted + 5) |lag| {
                    var cross: f64 = 0;
                    var xx: f64 = 0;
                    var yy: f64 = 0;
                    for (out[0..3000], out[lag..][0..3000]) |x, y| {
                        cross += x * y;
                        xx += x * x;
                        yy += y * y;
                    }
                    const corr = cross / @sqrt(@max(xx * yy, 1e-20));
                    if (corr > top) {
                        top = corr;
                        best = lag;
                    }
                }
                try std.testing.expect(top > 0.93);
                try std.testing.expect(best >= wanted - 1 and best <= wanted + 1);
            }
        }
    }
}

test "MegaParsec Modal Brigade has eight exciters, stereo beating, inversion and external strikes" {
    var t = Tone{};
    var hashes: [exciters.len]f64 = @splat(0);
    for (0..exciters.len) |k| {
        t.reset(34);
        var mismatch: f32 = 0;
        const p = Params{ .hz = 246.94, .rate = 48000, .exciter = @intCast(k), .noise = 0, .clock = 0, .feedback = 0.985, .spread = 1 };
        for (0..5000) |i| {
            const y = t.tick(p);
            mismatch += @abs(y[0] - y[1]);
            hashes[k] += y[0] * @as(f32, @floatFromInt(i + 1));
        }
        try std.testing.expect(mismatch > 0.05);
        for (hashes[0..k]) |other| try std.testing.expect(@abs(other - hashes[k]) > 0.01);
    }
    for ([_]bool{ false, true }) |flip| {
        t.reset(414);
        var p = Params{ .rate = 48000, .hz = 200, .level = 0, .noise = 0, .clock = 0, .wet = 1, .input = 0.2, .invert = flip };
        _ = t.tick(p);
        p.input = 0;
        var peak: f32 = 0;
        for (1..515) |i| {
            const out = t.tick(p);
            try std.testing.expectEqual(out[0], out[1]);
            if (i >= 470 and @abs(out[0]) > @abs(peak)) peak = out[0];
        }
        try std.testing.expect(if (flip) peak < -0.005 else peak > 0.005);
    }
}

test "MegaParsec rings retain no stale samples after retrigger and decay under feedback" {
    var t = Tone{};
    for ([_]bool{ false, true }) |ks| {
        t.reset(355);
        var p = Params{ .ks = ks, .rate = 48000, .hz = 110, .exciter = 0, .feedback = 0.9, .level = 0.9, .wet = 1, .drive = 1, .noise = 0, .clock = 0, .spread = 0.7 };
        var early: f64 = 0;
        var late: f64 = 0;
        for (0..24000) |i| {
            const out = t.tick(p);
            if (i > 2000 and i < 4000) early += out[0] * out[0];
            if (i >= 22000) late += out[0] * out[0];
        }
        try std.testing.expect(early > 0.001 and late < 0.01 * early);
        t.reset(355);
        p.level = 0;
        for (0..9000) |_| try std.testing.expectEqual([2]f32{ 0, 0 }, t.tick(p));
    }
}

test "MegaParsec strings bound extreme controls and preserve deep bass at high rates" {
    var t = Tone{};
    const inf = std.math.inf(f32);
    for ([_]bool{ false, true }) |ks| {
        t.reset(1621);
        var p = Params{ .ks = ks, .hz = 10, .rate = 192000, .noise = 0, .clock = 0, .feedback = 0.99, .level = 0, .input = 0.5, .wet = 1, .tone = 1, .damping = 0 };
        for (0..8) |_| _ = t.tick(p);
        p.input = 0;
        var peak: f32 = 0;
        for (8..19300) |n| {
            const y = t.tick(p);
            if (n > 19000) peak = @max(peak, @abs(y[0]));
        }
        try std.testing.expect(peak > 0.01);
        for (0..18000) |i| {
            p.hz = if (i % 57 == 0) inf else @as(f32, @floatFromInt(i));
            p.stiffness = if (i & 1 == 1) -1 else 1;
            p.feedback = 2;
            p.input = if (i % 131 == 0) std.math.nan(f32) else if (i % 41 == 0) inf else -30;
            p.drive = 1;
            p.drift = 1;
            p.spread = 1;
            for (t.tick(p)) |sample| try std.testing.expect(std.math.isFinite(sample) and @abs(sample) <= 2.01);
        }
    }
}
