//! A plucked string: noise that runs around a delay line.
const math = @import("math.zig");
const limit = math.limit;
const limitInt = math.limitInt;
const fl = math.fl;
const int = math.int;

pub const KarplusParams = struct {
    decay: f32 = 0.996,
    brightness: f32 = 0.5,
    stiffness: f32 = 0,
    morph: f32 = 0,
    position: f32 = 0.3,
};

pub const KarplusStrong = struct {
    const k_max_delay_samples = 8192;
    delay_buffer: [8192]f32 = @splat(0),
    buf_len: i32 = k_max_delay_samples,
    write_idx: i32 = 0,
    last_lpf_out: f32 = 0,
    last_apf_in: f32 = 0,
    last_apf_out: f32 = 0,
    frequency: f32 = 440,
    sr: f64 = 48000,
    active: bool = false,
    noise_seed: u32 = 12345,

    pub fn isActive(self: *const KarplusStrong) bool {
        return self.active;
    }

    pub fn prepare(self: *KarplusStrong, sample_rate: f64) void {
        self.sr = if (sample_rate > 0) sample_rate else 48000;
        self.buf_len = k_max_delay_samples;
        self.reset();
    }

    pub fn reset(self: *KarplusStrong) void {
        @memset(&self.delay_buffer, 0);
        self.write_idx = 0;
        self.last_lpf_out = 0;
        self.last_apf_in = 0;
        self.last_apf_out = 0;
        self.active = false;
    }

    pub fn setFrequency(self: *KarplusStrong, hz: f32) void {
        self.frequency = limit(20, 20000, hz);
    }

    pub fn nextNoise(self: *KarplusStrong) f32 {
        self.noise_seed = self.noise_seed *% 1664525 +% 1013904223;
        return fl(@as(i32, @bitCast(self.noise_seed))) / 0x80000000;
    }

    pub fn readInterpolated(self: *const KarplusStrong, delay_samples: f32) f32 {
        const n = limitInt(1, self.buf_len - 2, int(delay_samples));
        const frac = delay_samples - fl(n);
        const r0 = @rem(self.write_idx - n + self.buf_len, self.buf_len);
        const r1 = @rem(self.write_idx - n - 1 + self.buf_len, self.buf_len);
        return self.delay_buffer[@intCast(r0)] * (1 - frac) + self.delay_buffer[@intCast(r1)] * frac;
    }

    pub fn pluck(self: *KarplusStrong, velocity: f32, params: KarplusParams) void {
        const period_samples = self.sr / @max(1, @as(f64, self.frequency));
        const pluck_len = limitInt(2, self.buf_len - 1, int(period_samples));
        const comb_delay = limitInt(1, pluck_len - 1, int(fl(pluck_len) * params.position));
        for (0..@intCast(pluck_len)) |i| {
            const noise = self.nextNoise();
            const glitch = @as(f32, if (@rem(@as(i32, @intCast(i)), 4) > 1) 1 else -1);
            var excitation: f32 = noise + params.morph * (glitch - noise);
            const prev_idx = @rem(self.write_idx - comb_delay + self.buf_len, self.buf_len);
            excitation -= 0.5 * self.delay_buffer[@intCast(prev_idx)];
            self.delay_buffer[@intCast(self.write_idx)] = excitation * velocity;
            self.write_idx += 1;
            if (self.write_idx >= self.buf_len) self.write_idx = 0;
        }
        self.last_lpf_out = 0;
        self.last_apf_in = 0;
        self.last_apf_out = 0;
        self.active = true;
    }

    pub fn processSample(self: *KarplusStrong, params: KarplusParams) f32 {
        if (!self.active) return 0;
        const period_samples = self.sr / @max(1, @as(f64, self.frequency));
        const read_delay = limit(1, fl(self.buf_len - 2), @as(f32, @floatCast(period_samples)) - 0.5);
        var sample: f32 = self.readInterpolated(read_delay);
        const g = limit(-0.95, 0.95, params.stiffness);
        const apf_out = -g * sample + self.last_apf_in + g * self.last_apf_out;
        self.last_apf_in = sample;
        self.last_apf_out = apf_out;
        sample = apf_out;
        const brightness = limit(0, 1, params.brightness);
        const lpf_out = sample * brightness + self.last_lpf_out * (1 - brightness);
        self.last_lpf_out = lpf_out;
        const out = lpf_out * limit(0.9, 0.9999, params.decay);
        self.delay_buffer[@intCast(self.write_idx)] = out;
        self.write_idx += 1;
        if (self.write_idx >= self.buf_len) self.write_idx = 0;
        if (@abs(out) < 1.0e-6) self.active = false;
        return out;
    }
};
