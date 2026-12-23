//! A bass drum, snare, hi-hat and cymbal in the manner of the 606.
const math = @import("math.zig");
const parts = @import("parts.zig");
const Random = math.Random;
const tau = math.tau;
const limit = math.limit;
const fl = math.fl;
const tanh = math.tanh;
const sin = math.sin;
const OnePoleLPF = parts.OnePoleLPF;
const OnePoleHPF = parts.OnePoleHPF;
const SimpleBandpass = parts.SimpleBandpass;
const TransistorStage = parts.TransistorStage;
const TransistorNoise = parts.TransistorNoise;
const TransistorSwitch = parts.TransistorSwitch;
const RCEnvelope = parts.RCEnvelope;

pub const ElectroBass606Voice = struct {
    sample_rate: f64 = 44100,
    trigger_switch: TransistorSwitch = .{},
    amp_cap: RCEnvelope = .{},
    pitch_cap: RCEnvelope = .{},
    click_cap: RCEnvelope = .{},
    transistor: TransistorStage = .{},
    tone: OnePoleLPF = .{},
    phase: f32 = 0,
    base_freq: f32 = 58,
    pitch_sweep_hz: f32 = 65,
    decay_ms: f32 = 180,
    pitch_decay_ms: f32 = 38,
    click_decay_ms: f32 = 2,
    click_level: f32 = 0.08,
    tone_cutoff_hz: f32 = 7000,
    level: f32 = 0.85,

    pub fn prepare(self: *ElectroBass606Voice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.trigger_switch.prepare(self.sample_rate);
        self.trigger_switch.setAttackMs(0.08);
        self.trigger_switch.setReleaseMs(0.25);
        self.amp_cap.prepare(self.sample_rate);
        self.amp_cap.setAttackMs(0.04);
        self.amp_cap.setDecayMs(self.decay_ms);
        self.pitch_cap.prepare(self.sample_rate);
        self.pitch_cap.setAttackMs(0.02);
        self.pitch_cap.setDecayMs(self.pitch_decay_ms);
        self.click_cap.prepare(self.sample_rate);
        self.click_cap.setAttackMs(0.01);
        self.click_cap.setDecayMs(self.click_decay_ms);
        self.transistor.prepare(self.sample_rate);
        self.transistor.setGain(2.4);
        self.transistor.setBias(0.08);
        self.transistor.setAsymmetry(0.18);
        self.transistor.setOutputTrim(0.8);
        self.tone.prepare(self.sample_rate);
        self.tone.setCutoff(self.tone_cutoff_hz);
        self.reset();
    }

    pub fn reset(self: *ElectroBass606Voice) void {
        self.phase = 0;
        self.trigger_switch.reset();
        self.amp_cap.reset();
        self.pitch_cap.reset();
        self.click_cap.reset();
        self.transistor.reset();
        self.tone.reset();
    }

    pub fn trigger(self: *ElectroBass606Voice, velocity: f32, accent: f32) void {
        self.trigger_switch.reset();
        const trigger_level = limit(0, 1.5, velocity * (0.8 + accent * 0.5));
        var switched: f32 = 0;
        for (0..4) |_| {
            switched = self.trigger_switch.processGate(trigger_level);
        }
        self.amp_cap.trigger(switched);
        self.pitch_cap.trigger(switched);
        self.click_cap.trigger(switched);
        self.phase = 0;
    }

    pub fn processSample(self: *ElectroBass606Voice) f32 {
        if (!self.amp_cap.isActive()) return 0;
        const amp = self.amp_cap.process();
        const pitch_env = self.pitch_cap.process();
        const click = self.click_cap.process();
        const freq = limit(20, @as(f32, @floatCast(self.sample_rate)) * 0.35, self.base_freq + self.pitch_sweep_hz * pitch_env);
        self.phase += tau * freq / @as(f32, @floatCast(self.sample_rate));
        if (self.phase >= tau) self.phase -= tau;
        const body = sin(self.phase);
        const attack = click * self.click_level;
        var out: f32 = body * amp + attack;
        out = self.tone.process(out);
        out = self.transistor.process(out);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const ElectroBass606Voice) bool {
        return self.amp_cap.isActive();
    }

    pub fn setTune(self: *ElectroBass606Voice, hz: f32) void {
        self.base_freq = limit(35, 100, hz);
    }

    pub fn setDecay(self: *ElectroBass606Voice, ms: f32) void {
        self.decay_ms = limit(40, 1000, ms);
        self.amp_cap.setDecayMs(self.decay_ms);
    }

    pub fn setPitchSweep(self: *ElectroBass606Voice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 220, hz);
    }

    pub fn setPitchDecay(self: *ElectroBass606Voice, ms: f32) void {
        self.pitch_decay_ms = limit(5, 300, ms);
        self.pitch_cap.setDecayMs(self.pitch_decay_ms);
    }

    pub fn setClick(self: *ElectroBass606Voice, amount: f32) void {
        self.click_level = limit(0, 0.6, amount);
    }

    pub fn setClickDecay(self: *ElectroBass606Voice, ms: f32) void {
        self.click_decay_ms = limit(0.5, 30, ms);
        self.click_cap.setDecayMs(self.click_decay_ms);
    }

    pub fn setTone(self: *ElectroBass606Voice, hz: f32) void {
        self.tone_cutoff_hz = limit(500, 12000, hz);
        self.tone.setCutoff(self.tone_cutoff_hz);
    }

    pub fn setTransistorGain(self: *ElectroBass606Voice, amount: f32) void {
        self.transistor.setGain(amount);
    }

    pub fn setTransistorBias(self: *ElectroBass606Voice, amount: f32) void {
        self.transistor.setBias(amount);
    }

    pub fn setTransistorAsymmetry(self: *ElectroBass606Voice, amount: f32) void {
        self.transistor.setAsymmetry(amount);
    }

    pub fn setLeakage(self: *ElectroBass606Voice, amount: f32) void {
        self.amp_cap.setLeakage(amount);
        self.pitch_cap.setLeakage(amount * 0.7);
    }

    pub fn setLevel(self: *ElectroBass606Voice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }
};

pub const ElectroSnare606Voice = struct {
    sample_rate: f64 = 44100,
    body_env: RCEnvelope = .{},
    noise_env: RCEnvelope = .{},
    noise: TransistorNoise = .{},
    noise_bandpass: SimpleBandpass = .{},
    highpass: OnePoleHPF = .{},
    output_transistor: TransistorStage = .{},
    phase: f32 = 0,
    body_freq: f32 = 190,
    body_decay_ms: f32 = 80,
    noise_decay_ms: f32 = 125,
    noise_freq: f32 = 3100,
    noise_q: f32 = 0.8,
    body_level: f32 = 0.32,
    noise_level: f32 = 0.95,
    level: f32 = 0.75,

    pub fn prepare(self: *ElectroSnare606Voice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.body_env.prepare(self.sample_rate);
        self.body_env.setAttackMs(0.04);
        self.body_env.setDecayMs(self.body_decay_ms);
        self.noise_env.prepare(self.sample_rate);
        self.noise_env.setAttackMs(0.03);
        self.noise_env.setDecayMs(self.noise_decay_ms);
        self.noise.prepare(self.sample_rate);
        self.noise_bandpass.prepare(self.sample_rate);
        self.noise_bandpass.setParams(self.noise_freq, self.noise_q);
        self.highpass.prepare(self.sample_rate);
        self.highpass.setCutoff(180);
        self.output_transistor.prepare(self.sample_rate);
        self.output_transistor.setGain(1.8);
        self.output_transistor.setBias(0.04);
        self.output_transistor.setAsymmetry(0.22);
        self.output_transistor.setOutputTrim(0.8);
        self.reset();
    }

    pub fn reset(self: *ElectroSnare606Voice) void {
        self.phase = 0;
        self.body_env.reset();
        self.noise_env.reset();
        self.noise.reset();
        self.noise_bandpass.reset();
        self.highpass.reset();
        self.output_transistor.reset();
    }

    pub fn trigger(self: *ElectroSnare606Voice, velocity: f32, accent: f32) void {
        const amount = limit(0, 1.5, velocity * (0.8 + accent * 0.5));
        self.body_env.trigger(amount);
        self.noise_env.trigger(amount);
        self.phase = 0;
    }

    pub fn processSample(self: *ElectroSnare606Voice) f32 {
        if (!self.body_env.isActive() and !self.noise_env.isActive()) return 0;
        const body_amp = self.body_env.process();
        const noise_amp = self.noise_env.process();
        self.phase += tau * self.body_freq / @as(f32, @floatCast(self.sample_rate));
        if (self.phase >= tau) self.phase -= tau;
        var body: f32 = sin(self.phase);
        body += 0.18 * sin(self.phase * 2);
        var n: f32 = self.noise.process();
        n = self.noise_bandpass.process(n);
        var out: f32 = body * body_amp * self.body_level;
        out += n * noise_amp * self.noise_level;
        out = self.highpass.process(out);
        out = self.output_transistor.process(out);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const ElectroSnare606Voice) bool {
        return self.body_env.isActive() or self.noise_env.isActive();
    }

    pub fn setTune(self: *ElectroSnare606Voice, hz: f32) void {
        self.body_freq = limit(120, 350, hz);
    }

    pub fn setBodyDecay(self: *ElectroSnare606Voice, ms: f32) void {
        self.body_decay_ms = limit(20, 500, ms);
        self.body_env.setDecayMs(self.body_decay_ms);
    }

    pub fn setNoiseDecay(self: *ElectroSnare606Voice, ms: f32) void {
        self.noise_decay_ms = limit(20, 900, ms);
        self.noise_env.setDecayMs(self.noise_decay_ms);
    }

    pub fn setNoiseTone(self: *ElectroSnare606Voice, hz: f32) void {
        self.noise_freq = limit(800, 9000, hz);
        self.noise_bandpass.setParams(self.noise_freq, self.noise_q);
    }

    pub fn setNoiseQ(self: *ElectroSnare606Voice, q: f32) void {
        self.noise_q = limit(0.2, 8, q);
        self.noise_bandpass.setParams(self.noise_freq, self.noise_q);
    }

    pub fn setNoiseDrive(self: *ElectroSnare606Voice, gain: f32) void {
        self.noise.setDrive(gain);
    }

    pub fn setNoiseDrift(self: *ElectroSnare606Voice, amount: f32) void {
        self.noise.setDrift(amount);
    }

    pub fn setBodyLevel(self: *ElectroSnare606Voice, amount: f32) void {
        self.body_level = limit(0, 1.5, amount);
    }

    pub fn setNoiseLevel(self: *ElectroSnare606Voice, amount: f32) void {
        self.noise_level = limit(0, 2, amount);
    }

    pub fn setTransistorGain(self: *ElectroSnare606Voice, amount: f32) void {
        self.output_transistor.setGain(amount);
    }

    pub fn setTransistorBias(self: *ElectroSnare606Voice, amount: f32) void {
        self.output_transistor.setBias(amount);
    }

    pub fn setLevel(self: *ElectroSnare606Voice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }
};

pub const ElectroHat606Voice = struct {
    sample_rate: f64 = 44100,
    env: RCEnvelope = .{},
    transistor_mixer: TransistorStage = .{},
    highpass: OnePoleHPF = .{},
    bandpass: SimpleBandpass = .{},
    output_transistor: TransistorStage = .{},
    random: Random = .{ .seed = 1 },
    phases: [6]f32 = @splat(0),
    base_hz: f32 = 430,
    decay_ms: f32 = 80,
    spread: f32 = 0.55,
    level: f32 = 0.72,

    pub fn prepare(self: *ElectroHat606Voice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.env.prepare(self.sample_rate);
        self.env.setAttackMs(0.02);
        self.env.setDecayMs(self.decay_ms);
        self.transistor_mixer.prepare(self.sample_rate);
        self.transistor_mixer.setGain(2);
        self.transistor_mixer.setBias(0.03);
        self.transistor_mixer.setAsymmetry(0.1);
        self.transistor_mixer.setOutputTrim(0.8);
        self.highpass.prepare(self.sample_rate);
        self.highpass.setCutoff(4000);
        self.bandpass.prepare(self.sample_rate);
        self.bandpass.setParams(8200, 1);
        self.output_transistor.prepare(self.sample_rate);
        self.output_transistor.setGain(1.4);
        self.output_transistor.setBias(0.02);
        self.output_transistor.setAsymmetry(0.16);
        self.output_transistor.setOutputTrim(0.75);
        self.reset();
    }

    pub fn reset(self: *ElectroHat606Voice) void {
        self.env.reset();
        self.transistor_mixer.reset();
        self.highpass.reset();
        self.bandpass.reset();
        self.output_transistor.reset();
        @memset(&self.phases, 0);
    }

    pub fn trigger(self: *ElectroHat606Voice, velocity: f32, accent: f32) void {
        self.env.trigger(limit(0, 1.5, velocity * (0.82 + accent * 0.42)));
        for (&self.phases) |*phase| {
            phase.* = self.random.float();
        }
    }

    pub fn processSample(self: *ElectroHat606Voice) f32 {
        if (!self.env.isActive()) return 0;
        const amp = self.env.process();
        var out: f32 = 0;
        const ratios: [6]f32 = .{ 1, 1.185, 1.529, 1.932, 2.238, 2.997 };
        for (0..self.phases.len) |i| {
            const spread_mul = 1 + self.spread * (fl(i) - 2.5) * 0.035;
            const freq = self.base_hz * ratios[i] * spread_mul;
            self.phases[i] += freq / @as(f32, @floatCast(self.sample_rate));
            if (self.phases[i] >= 1) self.phases[i] -= @floor(self.phases[i]);
            out += @as(f32, if (self.phases[i] < 0.5) 1 else -1);
        }
        out /= fl(self.phases.len);
        out = self.transistor_mixer.process(out);
        out = self.highpass.process(out);
        out = self.bandpass.process(out);
        out *= amp;
        out = self.output_transistor.process(out);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const ElectroHat606Voice) bool {
        return self.env.isActive();
    }

    pub fn setDecay(self: *ElectroHat606Voice, ms: f32) void {
        self.decay_ms = limit(8, 3000, ms);
        self.env.setDecayMs(self.decay_ms);
    }

    pub fn setMetalBase(self: *ElectroHat606Voice, hz: f32) void {
        self.base_hz = limit(180, 2400, hz);
    }

    pub fn setSpread(self: *ElectroHat606Voice, amount: f32) void {
        self.spread = limit(0, 1, amount);
    }

    pub fn setHighpass(self: *ElectroHat606Voice, hz: f32) void {
        self.highpass.setCutoff(limit(1000, 16000, hz));
    }

    pub fn setBandpass(self: *ElectroHat606Voice, hz: f32, q: f32) void {
        self.bandpass.setParams(limit(2000, 16000, hz), limit(0.2, 8, q));
    }

    pub fn setMixerDrive(self: *ElectroHat606Voice, gain: f32) void {
        self.transistor_mixer.setGain(gain);
    }

    pub fn setOutputBias(self: *ElectroHat606Voice, bias: f32) void {
        self.output_transistor.setBias(bias);
    }

    pub fn setLevel(self: *ElectroHat606Voice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }
};

pub const ElectroCymbal606Voice = struct {
    sample_rate: f64 = 44100,
    env: RCEnvelope = .{},
    snap_env: RCEnvelope = .{},
    transistor_mixer: TransistorStage = .{},
    highpass: OnePoleHPF = .{},
    bandpass: SimpleBandpass = .{},
    output_transistor: TransistorStage = .{},
    random: Random = .{ .seed = 1 },
    phases: [8]f32 = @splat(0),
    base_hz: f32 = 260,
    decay_ms: f32 = 1600,
    snap_decay_ms: f32 = 7,
    spread: f32 = 0.62,
    brightness: f32 = 0.68,
    snap_amount: f32 = 0.58,
    timbre_motion: f32 = 0.45,
    level: f32 = 0.7,

    pub fn prepare(self: *ElectroCymbal606Voice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.env.prepare(self.sample_rate);
        self.env.setAttackMs(0.03);
        self.env.setDecayMs(self.decay_ms);
        self.snap_env.prepare(self.sample_rate);
        self.snap_env.setAttackMs(0.01);
        self.snap_env.setDecayMs(self.snap_decay_ms);
        self.transistor_mixer.prepare(self.sample_rate);
        self.transistor_mixer.setGain(1.9);
        self.transistor_mixer.setBias(0.04);
        self.transistor_mixer.setAsymmetry(0.14);
        self.transistor_mixer.setOutputTrim(0.78);
        self.highpass.prepare(self.sample_rate);
        self.highpass.setCutoff(1800);
        self.bandpass.prepare(self.sample_rate);
        self.bandpass.setParams(6200, 0.7);
        self.output_transistor.prepare(self.sample_rate);
        self.output_transistor.setGain(1.35);
        self.output_transistor.setBias(0.03);
        self.output_transistor.setAsymmetry(0.18);
        self.output_transistor.setOutputTrim(0.76);
        self.reset();
    }

    pub fn reset(self: *ElectroCymbal606Voice) void {
        self.env.reset();
        self.snap_env.reset();
        self.transistor_mixer.reset();
        self.highpass.reset();
        self.bandpass.reset();
        self.output_transistor.reset();
        @memset(&self.phases, 0);
    }

    pub fn trigger(self: *ElectroCymbal606Voice, velocity: f32, accent: f32) void {
        self.env.trigger(limit(0, 1.5, velocity * (0.8 + accent * 0.45)));
        self.snap_env.trigger(limit(0, 1.5, velocity * (0.75 + accent * 0.35 + self.snap_amount * 0.25)));
        for (&self.phases) |*phase| {
            phase.* = self.random.float();
        }
    }

    pub fn processSample(self: *ElectroCymbal606Voice) f32 {
        if (!self.env.isActive() and !self.snap_env.isActive()) return 0;
        const amp = self.env.process();
        const snap = self.snap_env.process();
        const motion = snap * self.timbre_motion;
        var out: f32 = 0;
        const ratios: [8]f32 = .{ 1, 1.191, 1.427, 1.713, 2.089, 2.611, 3.097, 3.743 };
        for (0..self.phases.len) |i| {
            const partial = fl(i);
            const spread_mul = 1 + self.spread * (partial - 3.5) * 0.045;
            const strike_bend = 1 + motion * (0.09 + partial * 0.038);
            const freq = self.base_hz * ratios[i] * spread_mul;
            self.phases[i] += freq * strike_bend / @as(f32, @floatCast(self.sample_rate));
            if (self.phases[i] >= 1) self.phases[i] -= @floor(self.phases[i]);
            const pulse_width = limit(0.33, 0.67, 0.5 + @as(f32, if (@as(i32, @intCast(i)) & 1 == 0) 1 else -1) * motion * 0.11);
            const square = @as(f32, if (self.phases[i] < pulse_width) 1 else -1);
            out += tanh(square * (1.3 + self.brightness * 1.8 + motion * 1.9)) * (1 + snap * self.snap_amount * partial * 0.025);
        }
        out /= fl(self.phases.len);
        out += (self.random.float() * 2 - 1) * snap * self.snap_amount * (0.08 + self.brightness * 0.13);
        out = self.transistor_mixer.process(out);
        out = self.highpass.process(out);
        out = self.bandpass.process(out);
        out *= amp + snap * self.snap_amount * 0.28;
        out = self.output_transistor.process(out);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const ElectroCymbal606Voice) bool {
        return self.env.isActive() or self.snap_env.isActive();
    }

    pub fn setDecay(self: *ElectroCymbal606Voice, ms: f32) void {
        self.decay_ms = limit(25, 9000, ms);
        self.snap_decay_ms = limit(2, 28, 4 + @sqrt(self.decay_ms) * 0.12 - self.snap_amount * 1.8);
        self.env.setDecayMs(self.decay_ms);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setMetalBase(self: *ElectroCymbal606Voice, hz: f32) void {
        self.base_hz = limit(120, 1600, hz);
    }

    pub fn setSpread(self: *ElectroCymbal606Voice, amount: f32) void {
        self.spread = limit(0, 1, amount);
    }

    pub fn setBrightness(self: *ElectroCymbal606Voice, amount: f32) void {
        self.brightness = limit(0, 1, amount);
    }

    pub fn setSnap(self: *ElectroCymbal606Voice, amount: f32) void {
        self.snap_amount = limit(0, 1, amount);
        self.snap_decay_ms = limit(2, 28, 4 + @sqrt(self.decay_ms) * 0.12 - self.snap_amount * 1.8);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setTimbreMotion(self: *ElectroCymbal606Voice, amount: f32) void {
        self.timbre_motion = limit(0, 1, amount);
    }

    pub fn setHighpass(self: *ElectroCymbal606Voice, hz: f32) void {
        self.highpass.setCutoff(limit(500, 12000, hz));
    }

    pub fn setBandpass(self: *ElectroCymbal606Voice, hz: f32, q: f32) void {
        self.bandpass.setParams(limit(1200, 14000, hz), limit(0.2, 8, q));
    }

    pub fn setMixerDrive(self: *ElectroCymbal606Voice, gain: f32) void {
        self.transistor_mixer.setGain(gain);
    }

    pub fn setOutputBias(self: *ElectroCymbal606Voice, bias: f32) void {
        self.output_transistor.setBias(bias);
    }

    pub fn setLevel(self: *ElectroCymbal606Voice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }
};
