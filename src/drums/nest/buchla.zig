//! A bongo on a low-pass gate, whose vactrol is modelled as a lamp and a resistor.
const math = @import("math.zig");
const parts = @import("parts.zig");
const Random = math.Random;
const tau = math.tau;
const limit = math.limit;
const pow = math.pow;
const tanh = math.tanh;
const sin = math.sin;
const exp = math.exp;
const exp10 = math.exp10;
const log10 = math.log10;
const OnePoleLPF = parts.OnePoleLPF;
const OnePoleHPF = parts.OnePoleHPF;

pub const BuchlaVactrol = struct {
    const Parameters = struct {
        led_forward_voltage: f32 = 1.7,
        led_max_current_ma: f32 = 40,
        led_efficiency: f32 = 0.3,
        ldr_dark_resistance: f32 = 10000000,
        ldr_light_resistance: f32 = 100,
        attack_time_sec: f32 = 0.003,
        decay_time_sec: f32 = 0.25,
        gamma: f32 = 0.7,
        memory_factor: f32 = 0.15,
        temperature_coef: f32 = 0.005,
    };
    params: Parameters = .{},
    sample_rate: f64 = 44100,
    light_level: f32 = 0,
    memory_state: f32 = 0,
    thermal_energy: f32 = 25,
    current_resistance: f32 = 10000000,
    led_attack_coeff: f32 = 0.003,
    led_decay_coeff: f32 = 0.0001,
    ldr_attack_coeff: f32 = 0.003,
    ldr_decay_coeff: f32 = 0.0001,

    pub fn prepare(self: *BuchlaVactrol, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.updateTimeConstants();
        self.reset();
    }

    pub fn reset(self: *BuchlaVactrol) void {
        self.light_level = 0;
        self.memory_state = 0;
        self.thermal_energy = 25;
        self.current_resistance = self.params.ldr_dark_resistance;
    }

    pub fn process(self: *BuchlaVactrol, led_current_ma_in: f32) f32 {
        var led_current_ma = led_current_ma_in;
        led_current_ma = limit(0, self.params.led_max_current_ma, led_current_ma);
        const led_current_a = led_current_ma * 0.001;
        const led_voltage = self.params.led_forward_voltage * (1 - exp(-led_current_ma / 10));
        const led_power_watts = led_current_a * led_voltage;
        var light_output: f32 = led_power_watts * self.params.led_efficiency;
        const temp_factor = 1 - self.params.temperature_coef * (self.thermal_energy - 25);
        light_output *= limit(0.45, 1.25, temp_factor);
        const thermal_power = led_power_watts * (1 - self.params.led_efficiency) * 0.9;
        self.thermal_energy += (thermal_power * 120 - (self.thermal_energy - 25) * 0.015) / @as(f32, @floatCast(self.sample_rate));
        self.thermal_energy = limit(15, 85, self.thermal_energy);
        const max_optical_power = self.params.led_max_current_ma * 0.001 * self.params.led_forward_voltage * self.params.led_efficiency;
        const target_light = limit(0, 1.2, light_output / @max(0.000001, max_optical_power));
        const light_coeff = if (target_light > self.light_level) self.led_attack_coeff else self.led_decay_coeff;
        self.light_level += light_coeff * (target_light - self.light_level);
        self.light_level = limit(0, 1.2, self.light_level);
        const normalized_light = pow(limit(0, 1, self.light_level), self.params.gamma);
        const memory_coeff = if (normalized_light > self.memory_state) self.ldr_attack_coeff else self.ldr_decay_coeff;
        self.memory_state += memory_coeff * (normalized_light - self.memory_state);
        self.memory_state = limit(0, 1, self.memory_state);
        const effective_light = limit(0, 1, normalized_light + self.memory_state * self.params.memory_factor);
        const log_dark = log10(self.params.ldr_dark_resistance);
        const log_light = log10(self.params.ldr_light_resistance);
        const log_r = log_dark - effective_light * (log_dark - log_light);
        self.current_resistance = exp10(log_r);
        self.current_resistance *= 1 + self.params.temperature_coef * (self.thermal_energy - 25);
        self.current_resistance = limit(self.params.ldr_light_resistance, self.params.ldr_dark_resistance, self.current_resistance);
        return self.current_resistance;
    }

    pub fn getResistance(self: *const BuchlaVactrol) f32 {
        return self.current_resistance;
    }

    pub fn getResponse(self: *const BuchlaVactrol) f32 {
        const log_dark = log10(self.params.ldr_dark_resistance);
        const log_light = log10(self.params.ldr_light_resistance);
        const log_r = log10(limit(self.params.ldr_light_resistance, self.params.ldr_dark_resistance, self.current_resistance));
        return limit(0, 1, 1 - (log_r - log_light) / (log_dark - log_light));
    }

    pub fn setAttackTime(self: *BuchlaVactrol, ms: f32) void {
        self.params.attack_time_sec = limit(0.5, 50, ms) * 0.001;
        self.updateTimeConstants();
    }

    pub fn setDecayTime(self: *BuchlaVactrol, ms: f32) void {
        self.params.decay_time_sec = limit(5, 3000, ms) * 0.001;
        self.updateTimeConstants();
    }

    pub fn setGamma(self: *BuchlaVactrol, gamma: f32) void {
        self.params.gamma = limit(0.3, 1.2, gamma);
    }

    pub fn setMemory(self: *BuchlaVactrol, memory: f32) void {
        self.params.memory_factor = limit(0, 0.5, memory);
    }

    pub fn setDarkResistance(self: *BuchlaVactrol, ohms: f32) void {
        self.params.ldr_dark_resistance = limit(500000, 30000000, ohms);
    }

    pub fn stepFor(self: *const BuchlaVactrol, seconds: f32) f32 {
        return 1 - exp(-1 / @max(1, seconds * @as(f32, @floatCast(self.sample_rate))));
    }

    pub fn updateTimeConstants(self: *BuchlaVactrol) void {
        self.led_attack_coeff = self.stepFor(self.params.attack_time_sec);
        self.led_decay_coeff = self.stepFor(self.params.decay_time_sec);
        self.ldr_attack_coeff = self.stepFor(self.params.attack_time_sec * 0.6);
        self.ldr_decay_coeff = self.stepFor(self.params.decay_time_sec * 1.25);
    }
};

pub const BuchlaVactrolBongoVoice = struct {
    sample_rate: f64 = 44100,
    amp_vactrol: BuchlaVactrol = .{},
    cutoff_vactrol: BuchlaVactrol = .{},
    lpg_pole: OnePoleLPF = .{},
    output_highpass: OnePoleHPF = .{},
    random: Random = .{ .seed = 1 },
    phase: f32 = 0,
    pulse_current_ma: f32 = 0,
    pitch_env: f32 = 0,
    exciter_env: f32 = 0,
    pulse_coeff: f32 = 0.98,
    pitch_coeff: f32 = 0.99,
    exciter_coeff: f32 = 0.98,
    base_frequency: f32 = 180,
    pitch_sweep_hz: f32 = 140,
    pitch_decay_ms: f32 = 35,
    tone_amount: f32 = 0.55,
    snap: f32 = 0.45,
    resonance: f32 = 0.35,
    body_level: f32 = 0.85,
    harmonic_level: f32 = 0.18,
    noise_amount: f32 = 0.18,
    drive: f32 = 0.22,
    output_gain: f32 = 0.85,
    phase_reset: bool = true,
    active: bool = false,

    pub fn prepare(self: *BuchlaVactrolBongoVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.amp_vactrol.prepare(self.sample_rate);
        self.cutoff_vactrol.prepare(self.sample_rate);
        self.lpg_pole.prepare(self.sample_rate);
        self.output_highpass.prepare(self.sample_rate);
        self.output_highpass.setCutoff(18);
        self.updateCoefficients();
        self.reset();
    }

    pub fn reset(self: *BuchlaVactrolBongoVoice) void {
        self.amp_vactrol.reset();
        self.cutoff_vactrol.reset();
        self.lpg_pole.reset();
        self.output_highpass.reset();
        self.phase = 0;
        self.pulse_current_ma = 0;
        self.pitch_env = 0;
        self.exciter_env = 0;
        self.active = false;
    }

    pub fn trigger(self: *BuchlaVactrolBongoVoice, velocity: f32, accent: f32) void {
        const v = limit(0, 1, velocity);
        const a = limit(0, 1, accent);
        self.pulse_current_ma = limit(0, 40, 6 + v * 25 + a * 9 + self.snap * 5);
        self.pitch_env = v;
        self.exciter_env = limit(0, 1.5, v * (0.65 + self.snap * 0.5 + self.noise_amount * 0.2));
        self.active = true;
        if (self.phase_reset) self.phase = 0;
    }

    pub fn processSample(self: *BuchlaVactrolBongoVoice) f32 {
        _ = self.amp_vactrol.process(self.pulse_current_ma);
        _ = self.cutoff_vactrol.process(self.pulse_current_ma * (0.65 + self.tone_amount * 0.55));
        self.pulse_current_ma *= self.pulse_coeff;
        self.pitch_env *= self.pitch_coeff;
        self.exciter_env *= self.exciter_coeff;
        const amp_response = self.amp_vactrol.getResponse();
        const cutoff_response = self.cutoff_vactrol.getResponse();
        if (amp_response < 0.00008 and self.pulse_current_ma < 0.0005 and self.exciter_env < 0.0001) {
            self.active = false;
            return 0;
        }
        const freq = limit(12, 5000, self.base_frequency + self.pitch_sweep_hz * self.pitch_env);
        self.phase += tau * freq / @as(f32, @floatCast(self.sample_rate));
        if (self.phase >= tau) self.phase -= tau;
        const body = sin(self.phase) + self.harmonic_level * sin(self.phase * 2 + amp_response * 0.2);
        const noise = self.random.float() * 2 - 1;
        const strike_value = noise * self.noise_amount * (0.1 + self.exciter_env * 0.9);
        const source = body * self.body_level + strike_value;
        const cutoff = limit(25, 20000, 28 + pow(cutoff_response, 0.58) * (600 + self.tone_amount * 18800));
        self.lpg_pole.setCutoff(cutoff);
        const lowpassed = self.lpg_pole.process(source);
        const edge = (source - lowpassed) * self.resonance * amp_response * 0.34;
        const vca = amp_response * amp_response;
        var out: f32 = (lowpassed + edge) * vca;
        out = self.output_highpass.process(out);
        out = tanh(out * (1 + self.drive * 9));
        return out * self.output_gain;
    }

    pub fn isActive(self: *const BuchlaVactrolBongoVoice) bool {
        return self.active;
    }

    pub fn setBaseFrequency(self: *BuchlaVactrolBongoVoice, hz: f32) void {
        self.base_frequency = limit(18, 2200, hz);
    }

    pub fn setPitchSweep(self: *BuchlaVactrolBongoVoice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 2200, hz);
    }

    pub fn setPitchDecayMs(self: *BuchlaVactrolBongoVoice, ms: f32) void {
        self.pitch_decay_ms = limit(1, 1200, ms);
        self.updateCoefficients();
    }

    pub fn setVactrolAttackMs(self: *BuchlaVactrolBongoVoice, ms: f32) void {
        self.amp_vactrol.setAttackTime(ms);
        self.cutoff_vactrol.setAttackTime(ms * 0.88);
    }

    pub fn setVactrolDecayMs(self: *BuchlaVactrolBongoVoice, ms: f32) void {
        self.amp_vactrol.setDecayTime(ms);
        self.cutoff_vactrol.setDecayTime(ms * 0.76);
    }

    pub fn setTone(self: *BuchlaVactrolBongoVoice, amount: f32) void {
        self.tone_amount = limit(0, 1, amount);
    }

    pub fn setSnap(self: *BuchlaVactrolBongoVoice, amount: f32) void {
        self.snap = limit(0, 1, amount);
    }

    pub fn setResonance(self: *BuchlaVactrolBongoVoice, amount: f32) void {
        self.resonance = limit(0, 1, amount);
    }

    pub fn setBody(self: *BuchlaVactrolBongoVoice, amount: f32) void {
        self.body_level = limit(0, 1.8, amount);
    }

    pub fn setNoise(self: *BuchlaVactrolBongoVoice, amount: f32) void {
        self.noise_amount = limit(0, 1.5, amount);
    }

    pub fn setDrive(self: *BuchlaVactrolBongoVoice, amount: f32) void {
        self.drive = limit(0, 1, amount);
    }

    pub fn setGamma(self: *BuchlaVactrolBongoVoice, gamma: f32) void {
        self.amp_vactrol.setGamma(gamma);
        self.cutoff_vactrol.setGamma(gamma + 0.06);
    }

    pub fn setMemory(self: *BuchlaVactrolBongoVoice, memory: f32) void {
        self.amp_vactrol.setMemory(memory);
        self.cutoff_vactrol.setMemory(memory * 0.82);
    }

    pub fn setOutputGain(self: *BuchlaVactrolBongoVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn setPhaseReset(self: *BuchlaVactrolBongoVoice, should_reset: bool) void {
        self.phase_reset = should_reset;
    }

    pub fn coeffFromMs(self: *const BuchlaVactrolBongoVoice, ms: f32) f32 {
        return exp(-1 / @max(1, ms * 0.001 * @as(f32, @floatCast(self.sample_rate))));
    }

    pub fn updateCoefficients(self: *BuchlaVactrolBongoVoice) void {
        self.pulse_coeff = self.coeffFromMs(1.4);
        self.pitch_coeff = self.coeffFromMs(self.pitch_decay_ms);
        self.exciter_coeff = self.coeffFromMs(6);
    }
};
