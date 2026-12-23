//! A kick, snare, clap, hi-hat and cymbal after classic analog drum machines.
const math = @import("math.zig");
const parts = @import("parts.zig");
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const fl = math.fl;
const int = math.int;
const tanh = math.tanh;
const sin = math.sin;
const cos = math.cos;
const exp = math.exp;
const AnalogEnvelope = parts.AnalogEnvelope;
const OnePoleLPF = parts.OnePoleLPF;

pub const AnalogKickVoice = struct {
    sample_rate: f64 = 44100,
    amp_env: AnalogEnvelope = .{},
    pitch_env: AnalogEnvelope = .{},
    click_env: AnalogEnvelope = .{},
    punch_env: AnalogEnvelope = .{},
    tone_filter: OnePoleLPF = .{},
    random: Random = .{ .seed = 1 },
    phase: f32 = 0,
    base_freq: f32 = 50,
    pitch_sweep_hz: f32 = 120,
    decay_ms: f32 = 500,
    pitch_decay_ms: f32 = 80,
    click_decay_ms: f32 = 3,
    punch_decay_ms: f32 = 12,
    click_level: f32 = 0.15,
    punch_level: f32 = 0.35,
    drive: f32 = 2,
    tone_cutoff_hz: f32 = 8000,
    output_gain: f32 = 0.8,

    pub fn prepare(self: *AnalogKickVoice, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.amp_env.prepare(self.sample_rate);
        self.pitch_env.prepare(self.sample_rate);
        self.click_env.prepare(self.sample_rate);
        self.punch_env.prepare(self.sample_rate);
        self.tone_filter.prepare(self.sample_rate);
        self.amp_env.setDecayMs(self.decay_ms);
        self.pitch_env.setDecayMs(self.pitch_decay_ms);
        self.click_env.setDecayMs(self.click_decay_ms);
        self.punch_env.setDecayMs(self.punch_decay_ms);
        self.tone_filter.setCutoff(self.tone_cutoff_hz);
        self.reset();
    }

    pub fn reset(self: *AnalogKickVoice) void {
        self.phase = 0;
        self.amp_env.reset();
        self.pitch_env.reset();
        self.click_env.reset();
        self.punch_env.reset();
        self.tone_filter.reset();
    }

    pub fn trigger(self: *AnalogKickVoice, velocity: f32) void {
        const clamped_velocity = limit(0, 1, velocity);
        self.amp_env.trigger(clamped_velocity);
        self.pitch_env.trigger(1);
        self.click_env.trigger(clamped_velocity);
        self.punch_env.trigger(clamped_velocity);
        self.phase = 0;
    }

    pub fn processSample(self: *AnalogKickVoice) f32 {
        const amp = self.amp_env.process();
        const pitch_amount = self.pitch_env.process();
        const click_amount = self.click_env.process();
        const punch_amount = self.punch_env.process();
        if (!self.amp_env.isActive()) return 0;
        const current_freq = limit(20, @as(f32, @floatCast(self.sample_rate)) * 0.45, self.base_freq + self.pitch_sweep_hz * pitch_amount);
        const phase_inc = tau * current_freq / @as(f32, @floatCast(self.sample_rate));
        self.phase += phase_inc;
        if (self.phase >= tau) self.phase -= tau;
        const body = sin(self.phase);
        const punch = cos(self.phase) * punch_amount * self.punch_level;
        const click = self.generateClick() * click_amount * self.click_level;
        var sample: f32 = self.tone_filter.process(body * amp + punch);
        sample += click;
        sample = saturate(sample * self.drive);
        sample *= self.output_gain;
        return sample;
    }

    pub fn isActive(self: *const AnalogKickVoice) bool {
        return self.amp_env.isActive();
    }

    pub fn setBaseFrequency(self: *AnalogKickVoice, hz: f32) void {
        self.base_freq = limit(20, 120, hz);
    }

    pub fn setPitchSweep(self: *AnalogKickVoice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 300, hz);
    }

    pub fn setDecayMs(self: *AnalogKickVoice, ms: f32) void {
        self.decay_ms = limit(20, 2000, ms);
        self.amp_env.setDecayMs(self.decay_ms);
    }

    pub fn setPitchDecayMs(self: *AnalogKickVoice, ms: f32) void {
        self.pitch_decay_ms = limit(5, 1000, ms);
        self.pitch_env.setDecayMs(self.pitch_decay_ms);
    }

    pub fn setClickLevel(self: *AnalogKickVoice, level: f32) void {
        self.click_level = limit(0, 1, level);
    }

    pub fn setClickDecayMs(self: *AnalogKickVoice, ms: f32) void {
        self.click_decay_ms = limit(1, 50, ms);
        self.click_env.setDecayMs(self.click_decay_ms);
    }

    pub fn setPunch(self: *AnalogKickVoice, level: f32, new_decay_ms: f32) void {
        self.punch_level = limit(0, 1.5, level);
        self.punch_decay_ms = limit(1, 80, new_decay_ms);
        self.punch_env.setDecayMs(self.punch_decay_ms);
    }

    pub fn setDrive(self: *AnalogKickVoice, new_drive: f32) void {
        self.drive = limit(0.5, 20, new_drive);
    }

    pub fn setToneCutoff(self: *AnalogKickVoice, hz: f32) void {
        self.tone_cutoff_hz = limit(20, 20000, hz);
        self.tone_filter.setCutoff(self.tone_cutoff_hz);
    }

    pub fn setOutputGain(self: *AnalogKickVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn generateClick(self: *AnalogKickVoice) f32 {
        const noise = self.random.float() * 2 - 1;
        return 0.7 + 0.3 * noise;
    }

    fn saturate(x: f32) f32 {
        return tanh(x);
    }
};

pub fn whiteNoise(random: *Random) f32 {
    return random.float() * 2 - 1;
}

pub fn softClip(x: f32) f32 {
    return tanh(x);
}

pub const OnePoleHighpass = struct {
    lowpass: OnePoleLPF = .{},
    cutoff_hz: f32 = 800,

    pub fn prepare(self: *OnePoleHighpass, new_sample_rate: f64) void {
        self.lowpass.prepare(new_sample_rate);
        self.setCutoff(self.cutoff_hz);
    }

    pub fn reset(self: *OnePoleHighpass) void {
        self.lowpass.reset();
    }

    pub fn setCutoff(self: *OnePoleHighpass, hz: f32) void {
        self.cutoff_hz = hz;
        self.lowpass.setCutoff(hz);
    }

    pub fn process(self: *OnePoleHighpass, input: f32) f32 {
        return input - self.lowpass.process(input);
    }
};

pub const BandTone = struct {
    hp: OnePoleHighpass = .{},
    lp: OnePoleLPF = .{},
    low_hz: f32 = 800,
    high_hz: f32 = 12000,

    pub fn prepare(self: *BandTone, new_sample_rate: f64) void {
        self.hp.prepare(new_sample_rate);
        self.lp.prepare(new_sample_rate);
        self.setBand(self.low_hz, self.high_hz);
    }

    pub fn reset(self: *BandTone) void {
        self.hp.reset();
        self.lp.reset();
    }

    pub fn setBand(self: *BandTone, new_low_hz: f32, new_high_hz: f32) void {
        self.low_hz = @max(20, new_low_hz);
        self.high_hz = @max(self.low_hz + 20, new_high_hz);
        self.hp.setCutoff(self.low_hz);
        self.lp.setCutoff(self.high_hz);
    }

    pub fn process(self: *BandTone, input: f32) f32 {
        return self.lp.process(self.hp.process(input));
    }
};

pub const AnalogSnareVoice = struct {
    sample_rate: f64 = 44100,
    body_env: AnalogEnvelope = .{},
    noise_env: AnalogEnvelope = .{},
    pitch_env: AnalogEnvelope = .{},
    click_env: AnalogEnvelope = .{},
    noise_tone: BandTone = .{},
    random: Random = .{ .seed = 1 },
    body_phase: f32 = 0,
    shell_phase: f32 = 0,
    tune_hz: f32 = 190,
    shell_ratio: f32 = 1.47,
    pitch_sweep_hz: f32 = 80,
    body_decay_ms: f32 = 240,
    noise_decay_ms: f32 = 170,
    pitch_decay_ms: f32 = 35,
    click_decay_ms: f32 = 2,
    body_level: f32 = 0.55,
    noise_level: f32 = 0.85,
    click_level: f32 = 0.22,
    drive: f32 = 0.25,
    tone: f32 = 0.65,
    output_gain: f32 = 0.8,

    pub fn prepare(self: *AnalogSnareVoice, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.body_env.prepare(self.sample_rate);
        self.noise_env.prepare(self.sample_rate);
        self.pitch_env.prepare(self.sample_rate);
        self.click_env.prepare(self.sample_rate);
        self.noise_tone.prepare(self.sample_rate);
        self.body_env.setDecayMs(self.body_decay_ms);
        self.noise_env.setDecayMs(self.noise_decay_ms);
        self.pitch_env.setDecayMs(self.pitch_decay_ms);
        self.click_env.setDecayMs(self.click_decay_ms);
        self.setTone(self.tone);
        self.reset();
    }

    pub fn reset(self: *AnalogSnareVoice) void {
        self.body_phase = 0;
        self.shell_phase = 0;
        self.body_env.reset();
        self.noise_env.reset();
        self.pitch_env.reset();
        self.click_env.reset();
        self.noise_tone.reset();
    }

    pub fn trigger(self: *AnalogSnareVoice, velocity: f32) void {
        const v = limit(0, 1, velocity);
        self.body_env.trigger(v);
        self.noise_env.trigger(v);
        self.pitch_env.trigger(1);
        self.click_env.trigger(v);
        self.body_phase = 0;
        self.shell_phase = pi / 2.0;
    }

    pub fn processSample(self: *AnalogSnareVoice) f32 {
        const body_amp = self.body_env.process();
        const noise_amp = self.noise_env.process();
        const click_amp = self.click_env.process();
        if (!self.body_env.isActive() and !self.noise_env.isActive() and !self.click_env.isActive()) return 0;
        const pitch = self.pitch_env.process();
        const freq = limit(45, @as(f32, @floatCast(self.sample_rate)) * 0.35, self.tune_hz + self.pitch_sweep_hz * pitch);
        self.advance(&self.body_phase, freq);
        self.advance(&self.shell_phase, freq * self.shell_ratio);
        const body = (sin(self.body_phase) * 0.82 + sin(self.shell_phase) * 0.18) * body_amp * self.body_level;
        const raw_noise_value = whiteNoise(&self.random);
        const wire = self.noise_tone.process(raw_noise_value) * noise_amp * self.noise_level;
        const click = (0.55 + 0.45 * raw_noise_value) * click_amp * self.click_level;
        const driven = (body + wire + click) * (1 + self.drive * 6);
        return softClip(driven) * self.output_gain;
    }

    pub fn isActive(self: *const AnalogSnareVoice) bool {
        return self.body_env.isActive() or self.noise_env.isActive() or self.click_env.isActive();
    }

    pub fn setTune(self: *AnalogSnareVoice, hz: f32) void {
        self.tune_hz = limit(45, 420, hz);
    }

    pub fn setPitchSweep(self: *AnalogSnareVoice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 700, hz);
    }

    pub fn setPitchDecayMs(self: *AnalogSnareVoice, ms: f32) void {
        self.pitch_decay_ms = limit(2, 400, ms);
        self.pitch_env.setDecayMs(self.pitch_decay_ms);
    }

    pub fn setBodyDecayMs(self: *AnalogSnareVoice, ms: f32) void {
        self.body_decay_ms = limit(20, 2000, ms);
        self.body_env.setDecayMs(self.body_decay_ms);
    }

    pub fn setNoiseDecayMs(self: *AnalogSnareVoice, ms: f32) void {
        self.noise_decay_ms = limit(10, 2500, ms);
        self.noise_env.setDecayMs(self.noise_decay_ms);
    }

    pub fn setBodyLevel(self: *AnalogSnareVoice, level: f32) void {
        self.body_level = limit(0, 1.5, level);
    }

    pub fn setNoiseLevel(self: *AnalogSnareVoice, level: f32) void {
        self.noise_level = limit(0, 1.5, level);
    }

    pub fn setClickLevel(self: *AnalogSnareVoice, level: f32) void {
        self.click_level = limit(0, 1, level);
    }

    pub fn setDrive(self: *AnalogSnareVoice, amount: f32) void {
        self.drive = limit(0, 1, amount);
    }

    pub fn setOutputGain(self: *AnalogSnareVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn setTone(self: *AnalogSnareVoice, amount: f32) void {
        self.tone = limit(0, 1, amount);
        self.noise_tone.setBand(600 + self.tone * 4200, 4200 + self.tone * 11800);
    }

    pub fn advance(self: *AnalogSnareVoice, phase: *f32, freq: f32) void {
        phase.* += tau * freq / @as(f32, @floatCast(self.sample_rate));
        if (phase.* >= tau) phase.* -= tau;
    }
};

pub const AnalogClapVoice = struct {
    sample_rate: f64 = 44100,
    body_env: AnalogEnvelope = .{},
    snap_env: AnalogEnvelope = .{},
    tail_env: AnalogEnvelope = .{},
    body_filter: BandTone = .{},
    snap_filter: BandTone = .{},
    tail_filter: BandTone = .{},
    air_filter: BandTone = .{},
    random: Random = .{ .seed = 1 },
    burst_starts_ms: [5]f32 = .{ 0, 10, 21, 35, 52 },
    diffusion_buffer: [4096]f32 = @splat(0),
    diffusion_index: usize = 0,
    sample_counter: i32 = 0,
    active: bool = false,
    velocity: f32 = 1,
    burst_samples: f32 = 760,
    burst_decay_samples: f32 = 170,
    decay_ms: f32 = 220,
    body_decay_ms: f32 = 95,
    snap_decay_ms: f32 = 12,
    burst_level: f32 = 0.58,
    tail_level: f32 = 0.72,
    body_level: f32 = 0.58,
    noise_level: f32 = 0.95,
    snap_level: f32 = 0.82,
    burst_spread: f32 = 0.45,
    pink_state: f32 = 0,
    tone: f32 = 0.55,
    drive: f32 = 0.28,
    output_gain: f32 = 0.82,

    pub fn prepare(self: *AnalogClapVoice, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.body_env.prepare(self.sample_rate);
        self.snap_env.prepare(self.sample_rate);
        self.tail_env.prepare(self.sample_rate);
        self.body_filter.prepare(self.sample_rate);
        self.snap_filter.prepare(self.sample_rate);
        self.tail_filter.prepare(self.sample_rate);
        self.air_filter.prepare(self.sample_rate);
        self.body_env.setDecayMs(self.body_decay_ms);
        self.snap_env.setDecayMs(self.snap_decay_ms);
        self.tail_env.setDecayMs(self.decay_ms);
        self.setTone(self.tone);
        self.reset();
    }

    pub fn reset(self: *AnalogClapVoice) void {
        self.body_env.reset();
        self.snap_env.reset();
        self.tail_env.reset();
        self.body_filter.reset();
        self.snap_filter.reset();
        self.tail_filter.reset();
        self.air_filter.reset();
        @memset(&self.diffusion_buffer, 0);
        self.diffusion_index = 0;
        self.pink_state = 0;
        self.sample_counter = 0;
        self.active = false;
        self.velocity = 1;
    }

    pub fn trigger(self: *AnalogClapVoice, new_velocity: f32) void {
        self.velocity = limit(0, 1, new_velocity);
        self.body_env.trigger(self.velocity);
        self.snap_env.trigger(self.velocity);
        self.tail_env.trigger(self.velocity);
        self.sample_counter = 0;
        self.active = true;
    }

    pub fn processSample(self: *AnalogClapVoice) f32 {
        if (!self.active) return 0;
        const burst = self.burstEnvelope();
        const body = self.body_env.process();
        const snap = self.snap_env.process();
        const tail = self.tail_env.process();
        const raw_noise_value = whiteNoise(&self.random);
        self.pink_state = self.pink_state * 0.965 + raw_noise_value * 0.035;
        const hand_noise = raw_noise_value * 0.76 + self.pink_state * 0.24;
        const body_layer = self.body_filter.process(hand_noise) * (body * self.body_level + burst * self.burst_level * 0.52);
        const snap_layer = self.snap_filter.process(raw_noise_value + hand_noise * 0.35) * (snap * self.snap_level + burst * self.burst_level);
        const tail_layer = self.tail_filter.process(hand_noise + raw_noise_value * 0.18) * tail * self.tail_level * self.noise_level;
        const air_layer = self.air_filter.process(raw_noise_value) * (burst * (0.1 + self.snap_level * 0.16) + tail * 0.07) * self.noise_level;
        const palm = (0.35 + 0.65 * @abs(raw_noise_value)) * burst * (0.1 + self.body_level * 0.1);
        var sample: f32 = body_layer + snap_layer + tail_layer + air_layer + palm;
        sample += self.diffuse(sample) * (0.22 + self.burst_spread * 0.18 + self.body_level * 0.06);
        sample = softClip(sample * (1.7 + self.drive * 10));
        sample *= self.output_gain;
        self.sample_counter += 1;
        const last_burst = int(@round(self.burst_starts_ms[self.burst_starts_ms.len - 1] * 0.001 * @as(f32, @floatCast(self.sample_rate))));
        if (!self.body_env.isActive() and !self.snap_env.isActive() and !self.tail_env.isActive() and fl(self.sample_counter) > fl(last_burst) + self.burst_samples) self.active = false;
        return sample;
    }

    pub fn isActive(self: *const AnalogClapVoice) bool {
        return self.active;
    }

    pub fn setDecayMs(self: *AnalogClapVoice, ms: f32) void {
        self.decay_ms = limit(20, 3000, ms);
        self.tail_env.setDecayMs(self.decay_ms);
    }

    pub fn setBodyDecayMs(self: *AnalogClapVoice, ms: f32) void {
        self.body_decay_ms = limit(10, 600, ms);
        self.body_env.setDecayMs(self.body_decay_ms);
    }

    pub fn setSnapDecayMs(self: *AnalogClapVoice, ms: f32) void {
        self.snap_decay_ms = limit(1, 80, ms);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setBurstSpacing(self: *AnalogClapVoice, amount: f32) void {
        self.burst_spread = limit(0, 1, amount);
        self.burst_starts_ms = .{ 0, 6.8 + self.burst_spread * 5.2, 14.5 + self.burst_spread * 10, 24 + self.burst_spread * 15.5, 39 + self.burst_spread * 19 };
    }

    pub fn setTone(self: *AnalogClapVoice, amount: f32) void {
        self.tone = limit(0, 1, amount);
        self.body_filter.setBand(360 + self.tone * 980, 1850 + self.tone * 3900);
        self.snap_filter.setBand(1450 + self.tone * 3600, 4800 + self.tone * 12000);
        self.tail_filter.setBand(680 + self.tone * 2400, 3100 + self.tone * 12400);
        self.air_filter.setBand(4500 + self.tone * 3300, 10500 + self.tone * 8200);
    }

    pub fn setDrive(self: *AnalogClapVoice, amount: f32) void {
        self.drive = limit(0, 1, amount);
    }

    pub fn setOutputGain(self: *AnalogClapVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn setBodyLevel(self: *AnalogClapVoice, level: f32) void {
        self.body_level = limit(0, 1.6, level);
    }

    pub fn setNoiseLevel(self: *AnalogClapVoice, level: f32) void {
        self.noise_level = limit(0, 1.8, level);
    }

    pub fn setSnapLevel(self: *AnalogClapVoice, level: f32) void {
        self.snap_level = limit(0, 1.4, level);
    }

    pub fn burstEnvelope(self: *const AnalogClapVoice) f32 {
        var burst: f32 = 0;
        for (0..self.burst_starts_ms.len) |i| {
            const start = int(@round(self.burst_starts_ms[i] * 0.001 * @as(f32, @floatCast(self.sample_rate))));
            const age = self.sample_counter - start;
            if (age >= 0 and fl(age) < self.burst_samples) {
                const weight = 1 - fl(i) * 0.075;
                burst += exp(-fl(age) / @max(1, self.burst_decay_samples)) * weight;
            }
        }
        return limit(0, 1.8, burst);
    }

    pub fn diffuse(self: *AnalogClapVoice, input: f32) f32 {
        const delay_samples = limitInt(32, @as(i32, @intCast(self.diffusion_buffer.len)) - 1, int(@round((5 + self.burst_spread * 18) * 0.001 * @as(f32, @floatCast(self.sample_rate)))));
        const read = (self.diffusion_index +% self.diffusion_buffer.len -% @as(usize, @intCast(delay_samples))) % self.diffusion_buffer.len;
        const delayed = self.diffusion_buffer[read];
        self.diffusion_buffer[self.diffusion_index] = input + delayed * (0.24 + self.drive * 0.18);
        self.diffusion_index = (self.diffusion_index +% 1) % self.diffusion_buffer.len;
        return delayed;
    }
};

pub const AnalogHiHatVoice = struct {
    sample_rate: f64 = 44100,
    amp_env: AnalogEnvelope = .{},
    tone_filter: BandTone = .{},
    random: Random = .{ .seed = 1 },
    phases: [6]f32 = @splat(0),
    base_hz: f32 = 420,
    decay_ms: f32 = 90,
    metal_level: f32 = 0.74,
    noise_level: f32 = 0.46,
    inharmonicity: f32 = 0.72,
    tone: f32 = 0.78,
    drive: f32 = 0.18,
    output_gain: f32 = 0.72,

    pub fn prepare(self: *AnalogHiHatVoice, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.amp_env.prepare(self.sample_rate);
        self.tone_filter.prepare(self.sample_rate);
        self.amp_env.setDecayMs(self.decay_ms);
        self.setTone(self.tone);
        self.reset();
    }

    pub fn reset(self: *AnalogHiHatVoice) void {
        self.amp_env.reset();
        self.tone_filter.reset();
        @memset(&self.phases, 0);
    }

    pub fn trigger(self: *AnalogHiHatVoice, velocity: f32) void {
        self.amp_env.trigger(limit(0, 1, velocity));
        for (&self.phases) |*phase| {
            phase.* = self.random.float() * tau;
        }
    }

    pub fn processSample(self: *AnalogHiHatVoice) f32 {
        const env = self.amp_env.process();
        if (!self.amp_env.isActive()) return 0;
        const ratios: [6]f32 = .{ 1, 1.342, 1.889, 2.211, 2.976, 3.76 };
        var metal: f32 = 0;
        for (0..self.phases.len) |i| {
            const freq = self.base_hz * ratios[i] * (1 + self.inharmonicity * fl(i) * 0.035);
            self.phases[i] += tau * freq / @as(f32, @floatCast(self.sample_rate));
            if (self.phases[i] >= tau) self.phases[i] -= tau;
            metal += @as(f32, if (sin(self.phases[i]) >= 0) 1 else -1);
        }
        metal /= fl(self.phases.len);
        const raw_noise_value = whiteNoise(&self.random);
        var sample: f32 = (metal * self.metal_level + raw_noise_value * self.noise_level) * env;
        sample = self.tone_filter.process(sample);
        sample = softClip(sample * (1 + self.drive * 7));
        return sample * self.output_gain;
    }

    pub fn isActive(self: *const AnalogHiHatVoice) bool {
        return self.amp_env.isActive();
    }

    pub fn setDecayMs(self: *AnalogHiHatVoice, ms: f32) void {
        self.decay_ms = limit(5, 1800, ms);
        self.amp_env.setDecayMs(self.decay_ms);
    }

    pub fn setBaseFrequency(self: *AnalogHiHatVoice, hz: f32) void {
        self.base_hz = limit(120, 2400, hz);
    }

    pub fn setMetalLevel(self: *AnalogHiHatVoice, level: f32) void {
        self.metal_level = limit(0, 1.5, level);
    }

    pub fn setNoiseLevel(self: *AnalogHiHatVoice, level: f32) void {
        self.noise_level = limit(0, 1.5, level);
    }

    pub fn setInharmonicity(self: *AnalogHiHatVoice, amount: f32) void {
        self.inharmonicity = limit(0, 1, amount);
    }

    pub fn setDrive(self: *AnalogHiHatVoice, amount: f32) void {
        self.drive = limit(0, 1, amount);
    }

    pub fn setOutputGain(self: *AnalogHiHatVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn setTone(self: *AnalogHiHatVoice, amount: f32) void {
        self.tone = limit(0, 1, amount);
        self.tone_filter.setBand(2800 + self.tone * 5200, 8000 + self.tone * 10500);
    }
};

pub const AnalogCymbalVoice = struct {
    sample_rate: f64 = 44100,
    amp_env: AnalogEnvelope = .{},
    shimmer_env: AnalogEnvelope = .{},
    snap_env: AnalogEnvelope = .{},
    tone_filter: BandTone = .{},
    random: Random = .{ .seed = 1 },
    phases: [8]f32 = @splat(0),
    base_hz: f32 = 190,
    decay_ms: f32 = 1800,
    shimmer_decay_ms: f32 = 2300,
    snap_decay_ms: f32 = 8,
    metal_level: f32 = 0.72,
    noise_level: f32 = 0.44,
    inharmonicity: f32 = 0.88,
    brightness: f32 = 0.72,
    tone: f32 = 0.72,
    snap_amount: f32 = 0.62,
    timbre_motion: f32 = 0.48,
    drive: f32 = 0.12,
    output_gain: f32 = 0.7,
    noise_state: f32 = 0,

    pub fn prepare(self: *AnalogCymbalVoice, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.amp_env.prepare(self.sample_rate);
        self.shimmer_env.prepare(self.sample_rate);
        self.snap_env.prepare(self.sample_rate);
        self.tone_filter.prepare(self.sample_rate);
        self.amp_env.setDecayMs(self.decay_ms);
        self.shimmer_env.setDecayMs(self.shimmer_decay_ms);
        self.snap_env.setDecayMs(self.snap_decay_ms);
        self.setTone(self.tone);
        self.reset();
    }

    pub fn reset(self: *AnalogCymbalVoice) void {
        self.amp_env.reset();
        self.shimmer_env.reset();
        self.snap_env.reset();
        self.tone_filter.reset();
        self.noise_state = 0;
        @memset(&self.phases, 0);
    }

    pub fn trigger(self: *AnalogCymbalVoice, velocity: f32) void {
        const v = limit(0, 1, velocity);
        self.amp_env.trigger(v);
        self.shimmer_env.trigger(v);
        self.snap_env.trigger(v * (0.58 + self.snap_amount * 0.62));
        for (&self.phases) |*phase| {
            phase.* = self.random.float() * tau;
        }
    }

    pub fn processSample(self: *AnalogCymbalVoice) f32 {
        const env = self.amp_env.process();
        const shimmer = self.shimmer_env.process();
        const snap = self.snap_env.process();
        if (!self.amp_env.isActive() and !self.shimmer_env.isActive() and !self.snap_env.isActive()) return 0;
        const ratios: [8]f32 = .{ 1, 1.271, 1.629, 2.043, 2.412, 2.973, 3.747, 4.869 };
        var metal: f32 = 0;
        const motion = snap * self.timbre_motion;
        for (0..self.phases.len) |i| {
            const partial = fl(i);
            const stretch = 1 + self.inharmonicity * partial * 0.052;
            const strike_bend = 1 + motion * (0.08 + partial * 0.035);
            self.phases[i] += tau * self.base_hz * ratios[i] * stretch / @as(f32, @floatCast(self.sample_rate));
            self.phases[i] += tau * self.base_hz * ratios[i] * stretch * (strike_bend - 1) / @as(f32, @floatCast(self.sample_rate));
            if (self.phases[i] >= tau) self.phases[i] -= tau;
            const partial_gain = 1 + snap * self.snap_amount * partial * 0.035;
            metal += tanh(sin(self.phases[i]) * (2.5 + self.brightness * 3.5 + motion * 2.6)) * partial_gain;
        }
        metal /= fl(self.phases.len);
        const raw_noise_value = whiteNoise(&self.random);
        self.noise_state = self.noise_state * 0.92 + raw_noise_value * 0.08;
        const bright_noise = raw_noise_value - self.noise_state;
        var sample: f32 = metal * (env * self.metal_level + snap * self.snap_amount * 0.34) + (raw_noise_value * shimmer + bright_noise * snap * (0.62 + self.brightness * 0.28)) * self.noise_level;
        sample = self.tone_filter.process(sample);
        sample = softClip(sample * (1 + self.drive * 5 + snap * self.snap_amount * 1.3));
        return sample * self.output_gain;
    }

    pub fn isActive(self: *const AnalogCymbalVoice) bool {
        return self.amp_env.isActive() or self.shimmer_env.isActive() or self.snap_env.isActive();
    }

    pub fn setDecayMs(self: *AnalogCymbalVoice, ms: f32) void {
        self.decay_ms = limit(25, 8000, ms);
        self.shimmer_decay_ms = limit(35, 9000, ms * (0.82 + @sqrt(self.decay_ms / 8000) * 0.34));
        self.snap_decay_ms = limit(3, 36, 5 + @sqrt(self.decay_ms) * 0.16 - self.snap_amount * 2.4);
        self.amp_env.setDecayMs(self.decay_ms);
        self.shimmer_env.setDecayMs(self.shimmer_decay_ms);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setBaseFrequency(self: *AnalogCymbalVoice, hz: f32) void {
        self.base_hz = limit(80, 1400, hz);
    }

    pub fn setMetalLevel(self: *AnalogCymbalVoice, level: f32) void {
        self.metal_level = limit(0, 1.5, level);
    }

    pub fn setNoiseLevel(self: *AnalogCymbalVoice, level: f32) void {
        self.noise_level = limit(0, 1.5, level);
    }

    pub fn setInharmonicity(self: *AnalogCymbalVoice, amount: f32) void {
        self.inharmonicity = limit(0, 1, amount);
    }

    pub fn setBrightness(self: *AnalogCymbalVoice, amount: f32) void {
        self.brightness = limit(0, 1, amount);
    }

    pub fn setSnap(self: *AnalogCymbalVoice, amount: f32) void {
        self.snap_amount = limit(0, 1, amount);
        self.snap_decay_ms = limit(3, 36, 5 + @sqrt(self.decay_ms) * 0.16 - self.snap_amount * 2.4);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setTimbreMotion(self: *AnalogCymbalVoice, amount: f32) void {
        self.timbre_motion = limit(0, 1, amount);
    }

    pub fn setDrive(self: *AnalogCymbalVoice, amount: f32) void {
        self.drive = limit(0, 1, amount);
    }

    pub fn setOutputGain(self: *AnalogCymbalVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn setTone(self: *AnalogCymbalVoice, amount: f32) void {
        self.tone = limit(0, 1, amount);
        self.tone_filter.setBand(1800 + self.tone * 3600, 6500 + self.tone * 12500);
    }
};
