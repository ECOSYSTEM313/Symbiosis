//! What the voices are built from: envelopes, one-pole filters, transistor stages and noise.
const math = @import("math.zig");
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const tanh = math.tanh;
const sin = math.sin;
const exp = math.exp;

pub const AnalogEnvelope = struct {
    sample_rate: f64 = 44100,
    value: f32 = 0,
    decay_time_ms: f32 = 200,
    coeff: f32 = 0.9995,
    active: bool = false,

    pub fn prepare(self: *AnalogEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
        self.setDecayMs(self.decay_time_ms);
    }

    pub fn reset(self: *AnalogEnvelope) void {
        self.value = 0;
        self.active = false;
    }

    pub fn trigger(self: *AnalogEnvelope, start_value: f32) void {
        self.value = @max(0, start_value);
        self.active = self.value > 0;
    }

    pub fn setDecayMs(self: *AnalogEnvelope, decay_ms: f32) void {
        self.decay_time_ms = @max(1, decay_ms);
        const decay_seconds = self.decay_time_ms * 0.001;
        self.coeff = exp(-1 / @as(f32, @floatCast(self.sample_rate * @as(f64, decay_seconds))));
    }

    pub fn process(self: *AnalogEnvelope) f32 {
        if (!self.active) return 0;
        self.value *= self.coeff;
        if (self.value < 0.00001) {
            self.value = 0;
            self.active = false;
        }
        return self.value;
    }

    pub fn isActive(self: *const AnalogEnvelope) bool {
        return self.active;
    }
};

pub const OnePoleLPF = struct {
    sample_rate: f64 = 44100,
    cutoff_hz: f32 = 8000,
    a0: f32 = 1,
    b1: f32 = 0,
    z1: f32 = 0,

    pub fn prepare(self: *OnePoleLPF, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
        self.setCutoff(self.cutoff_hz);
    }

    pub fn reset(self: *OnePoleLPF) void {
        self.z1 = 0;
    }

    pub fn setCutoff(self: *OnePoleLPF, hz: f32) void {
        const max_cutoff = @max(20, @as(f32, @floatCast(self.sample_rate)) * 0.49);
        self.cutoff_hz = limit(20, @min(20000, max_cutoff), hz);
        const x = exp(-tau * self.cutoff_hz / @as(f32, @floatCast(self.sample_rate)));
        self.a0 = 1 - x;
        self.b1 = x;
    }

    pub fn process(self: *OnePoleLPF, input: f32) f32 {
        self.z1 = input * self.a0 + self.z1 * self.b1;
        return self.z1;
    }
};

pub const OnePoleHPF = struct {
    lowpass: OnePoleLPF = .{},
    cutoff_hz: f32 = 80,

    pub fn prepare(self: *OnePoleHPF, new_sample_rate: f64) void {
        self.lowpass.prepare(new_sample_rate);
        self.setCutoff(self.cutoff_hz);
    }

    pub fn reset(self: *OnePoleHPF) void {
        self.lowpass.reset();
    }

    pub fn setCutoff(self: *OnePoleHPF, hz: f32) void {
        self.cutoff_hz = limit(20, 20000, hz);
        self.lowpass.setCutoff(self.cutoff_hz);
    }

    pub fn process(self: *OnePoleHPF, input: f32) f32 {
        return input - self.lowpass.process(input);
    }
};

pub const SimpleBandpass = struct {
    sample_rate: f64 = 44100,
    cutoff_hz: f32 = 3000,
    q: f32 = 0.8,
    f: f32 = 0.1,
    damping: f32 = 1,
    low: f32 = 0,
    band: f32 = 0,

    pub fn prepare(self: *SimpleBandpass, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
        self.setParams(self.cutoff_hz, self.q);
    }

    pub fn reset(self: *SimpleBandpass) void {
        self.low = 0;
        self.band = 0;
    }

    pub fn setParams(self: *SimpleBandpass, hz: f32, new_q: f32) void {
        const max_cutoff = @max(20, @as(f32, @floatCast(self.sample_rate)) * 0.24);
        self.cutoff_hz = limit(20, max_cutoff, hz);
        self.q = limit(0.2, 8, new_q);
        self.f = limit(0.001, 1.85, 2 * sin(pi * self.cutoff_hz / @as(f32, @floatCast(self.sample_rate))));
        self.damping = 1 / self.q;
    }

    pub fn process(self: *SimpleBandpass, input: f32) f32 {
        self.low += self.f * self.band;
        const high = input - self.low - self.damping * self.band;
        self.band += self.f * high;
        self.low = limit(-8, 8, self.low);
        self.band = limit(-8, 8, self.band);
        return self.band;
    }
};

pub const TransistorStage = struct {
    sample_rate: f64 = 44100,
    gain: f32 = 3,
    bias: f32 = 0,
    asymmetry: f32 = 0.15,
    output_trim: f32 = 0.75,
    dc_blocker: OnePoleHPF = .{},

    pub fn prepare(self: *TransistorStage, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.dc_blocker.prepare(self.sample_rate);
        self.dc_blocker.setCutoff(15);
    }

    pub fn reset(self: *TransistorStage) void {
        self.dc_blocker.reset();
    }

    pub fn setGain(self: *TransistorStage, new_gain: f32) void {
        self.gain = limit(0.1, 80, new_gain);
    }

    pub fn setBias(self: *TransistorStage, new_bias: f32) void {
        self.bias = limit(-2, 2, new_bias);
    }

    pub fn setAsymmetry(self: *TransistorStage, new_asymmetry: f32) void {
        self.asymmetry = limit(-1, 1, new_asymmetry);
    }

    pub fn setOutputTrim(self: *TransistorStage, trim: f32) void {
        self.output_trim = limit(0.001, 4, trim);
    }

    pub fn process(self: *TransistorStage, input: f32) f32 {
        const x = input + self.bias;
        var y: f32 = tanh(x * self.gain);
        y += self.asymmetry * 0.25 * x * x;
        y = limit(-1.5, 1.5, y);
        return self.dc_blocker.process(y * self.output_trim);
    }
};

pub const TransistorNoise = struct {
    sample_rate: f64 = 44100,
    random: Random = .{ .seed = 1 },
    transistor: TransistorStage = .{},
    highpass: OnePoleHPF = .{},
    lowpass: OnePoleLPF = .{},
    tone_hz: f32 = 12000,
    pink_state: f32 = 0,
    drift: f32 = 0,
    drift_amount: f32 = 0.02,

    pub fn prepare(self: *TransistorNoise, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.transistor.prepare(self.sample_rate);
        self.transistor.setGain(1.8);
        self.transistor.setBias(0.02);
        self.transistor.setAsymmetry(0.12);
        self.transistor.setOutputTrim(0.7);
        self.highpass.prepare(self.sample_rate);
        self.highpass.setCutoff(80);
        self.lowpass.prepare(self.sample_rate);
        self.lowpass.setCutoff(self.tone_hz);
        self.reset();
    }

    pub fn reset(self: *TransistorNoise) void {
        self.transistor.reset();
        self.highpass.reset();
        self.lowpass.reset();
        self.pink_state = 0;
        self.drift = 0;
    }

    pub fn process(self: *TransistorNoise) f32 {
        const white = self.random.float() * 2 - 1;
        self.pink_state = 0.985 * self.pink_state + 0.015 * white;
        var mixed: f32 = white * 0.75 + self.pink_state * 0.25;
        self.drift = 0.9995 * self.drift + 0.0005 * (self.random.float() * 2 - 1);
        mixed += self.drift * self.drift_amount;
        mixed = self.transistor.process(mixed);
        mixed = self.highpass.process(mixed);
        mixed = self.lowpass.process(mixed);
        return mixed;
    }

    pub fn setTone(self: *TransistorNoise, lowpass_hz: f32) void {
        self.tone_hz = limit(500, 20000, lowpass_hz);
        self.lowpass.setCutoff(self.tone_hz);
    }

    pub fn setDrive(self: *TransistorNoise, gain: f32) void {
        self.transistor.setGain(gain);
    }

    pub fn setDrift(self: *TransistorNoise, amount: f32) void {
        self.drift_amount = limit(0, 0.12, amount);
    }
};

pub const TransistorSwitch = struct {
    sample_rate: f64 = 44100,
    threshold: f32 = 0.2,
    leakage: f32 = 0.0005,
    attack_ms: f32 = 0.08,
    release_ms: f32 = 0.25,
    attack_coeff: f32 = 0,
    release_coeff: f32 = 0,
    state: f32 = 0,

    pub fn prepare(self: *TransistorSwitch, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.setAttackMs(0.08);
        self.setReleaseMs(0.25);
        self.reset();
    }

    pub fn reset(self: *TransistorSwitch) void {
        self.state = 0;
    }

    pub fn setThreshold(self: *TransistorSwitch, t: f32) void {
        self.threshold = limit(0, 1, t);
    }

    pub fn setAttackMs(self: *TransistorSwitch, ms: f32) void {
        self.attack_ms = limit(0.01, 10, ms);
        self.attack_coeff = self.coefficientFromMs(self.attack_ms);
    }

    pub fn setReleaseMs(self: *TransistorSwitch, ms: f32) void {
        self.release_ms = limit(0.01, 50, ms);
        self.release_coeff = self.coefficientFromMs(self.release_ms);
    }

    pub fn setLeakage(self: *TransistorSwitch, amount: f32) void {
        self.leakage = limit(0, 0.05, amount);
    }

    pub fn processGate(self: *TransistorSwitch, trigger_value: f32) f32 {
        const target: f32 = if (trigger_value > self.threshold) 1 else self.leakage;
        const coeff = if (target > self.state) self.attack_coeff else self.release_coeff;
        self.state = target + coeff * (self.state - target);
        return self.state;
    }

    pub fn coefficientFromMs(self: *const TransistorSwitch, ms: f32) f32 {
        return exp(-1 / @as(f32, @floatCast(self.sample_rate * @as(f64, ms) * 0.001)));
    }
};

pub const RCEnvelope = struct {
    sample_rate: f64 = 44100,
    capacitor_voltage: f32 = 0,
    gate: f32 = 0,
    attack_ms: f32 = 0.05,
    decay_ms: f32 = 150,
    attack_coeff: f32 = 0,
    decay_coeff: f32 = 0,
    leakage: f32 = 0.00001,
    clamp: f32 = 1,

    pub fn prepare(self: *RCEnvelope, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.setAttackMs(self.attack_ms);
        self.setDecayMs(self.decay_ms);
        self.reset();
    }

    pub fn reset(self: *RCEnvelope) void {
        self.capacitor_voltage = 0;
        self.gate = 0;
    }

    pub fn trigger(self: *RCEnvelope, amount: f32) void {
        self.gate = limit(0, 1.5, amount);
    }

    pub fn setAttackMs(self: *RCEnvelope, ms: f32) void {
        self.attack_ms = limit(0.01, 20, ms);
        self.attack_coeff = self.coeffFromMs(self.attack_ms);
    }

    pub fn setDecayMs(self: *RCEnvelope, ms: f32) void {
        self.decay_ms = limit(1, 5000, ms);
        self.decay_coeff = self.coeffFromMs(self.decay_ms);
    }

    pub fn setLeakage(self: *RCEnvelope, amount: f32) void {
        self.leakage = limit(0, 0.02, amount);
    }

    pub fn setClamp(self: *RCEnvelope, amount: f32) void {
        self.clamp = limit(0.1, 2, amount);
    }

    pub fn process(self: *RCEnvelope) f32 {
        if (self.gate > self.capacitor_voltage) {
            self.capacitor_voltage = self.gate + self.attack_coeff * (self.capacitor_voltage - self.gate);
        } else {
            self.capacitor_voltage *= self.decay_coeff;
        }
        self.gate *= 0.01;
        self.capacitor_voltage -= self.leakage * self.capacitor_voltage;
        self.capacitor_voltage = @min(self.capacitor_voltage, self.clamp);
        if (self.capacitor_voltage < 0.00001) self.capacitor_voltage = 0;
        return self.capacitor_voltage;
    }

    pub fn isActive(self: *const RCEnvelope) bool {
        return self.capacitor_voltage > 0.00001 or self.gate > 0.00001;
    }

    pub fn coeffFromMs(self: *const RCEnvelope, ms: f32) f32 {
        return exp(-1 / @as(f32, @floatCast(self.sample_rate * @as(f64, ms) * 0.001)));
    }
};

pub fn clampUnit(v: f32) f32 {
    return limit(0, 1, v);
}
