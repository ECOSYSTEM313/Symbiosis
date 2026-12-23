//! A bass drum, snare, hi-hat and cymbal in the manner of the 808, on a power supply that sags.
const math = @import("math.zig");
const parts = @import("parts.zig");
const Random = math.Random;
const tau = math.tau;
const limit = math.limit;
const fl = math.fl;
const tanh = math.tanh;
const cos = math.cos;
const exp = math.exp;
const OnePoleLPF = parts.OnePoleLPF;
const OnePoleHPF = parts.OnePoleHPF;
const SimpleBandpass = parts.SimpleBandpass;
const TransistorNoise = parts.TransistorNoise;

pub const LAPowerSupplyModel = struct {
    sample_rate: f64 = 44100,
    supply_scale: f32 = 1,
    current_draw: f32 = 0,
    sag_amount: f32 = 0.55,
    sag_coeff: f32 = 0.99,
    recover_coeff: f32 = 0.999,

    pub fn prepare(self: *LAPowerSupplyModel, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.sag_coeff = self.coeffFromMs(12);
        self.recover_coeff = self.coeffFromMs(220);
        self.reset();
    }

    pub fn reset(self: *LAPowerSupplyModel) void {
        self.supply_scale = 1;
        self.current_draw = 0;
    }

    pub fn setSagAmount(self: *LAPowerSupplyModel, amount: f32) void {
        self.sag_amount = limit(0, 1, amount);
    }

    pub fn addCurrentDraw(self: *LAPowerSupplyModel, amount: f32) void {
        self.current_draw += limit(0, 1, amount);
    }

    pub fn update(self: *LAPowerSupplyModel) void {
        const target = limit(0.78, 1.02, 1 - self.current_draw * self.sag_amount * 0.18);
        const coeff = if (target < self.supply_scale) self.sag_coeff else self.recover_coeff;
        self.supply_scale = target + coeff * (self.supply_scale - target);
        self.current_draw = 0;
    }

    pub fn getScale(self: *const LAPowerSupplyModel) f32 {
        return self.supply_scale;
    }

    pub fn coeffFromMs(self: *const LAPowerSupplyModel, ms: f32) f32 {
        return exp(-1 / @as(f32, @floatCast(self.sample_rate * @as(f64, ms) * 0.001)));
    }
};

pub const LADiodeEnvelope = struct {
    sample_rate: f64 = 44100,
    voltage: f32 = 0,
    gate: f32 = 0,
    charge_ms: f32 = 0.08,
    decay_ms: f32 = 300,
    charge_step: f32 = 0.1,
    decay_coeff: f32 = 0.999,
    gate_coeff: f32 = 0.04,
    leakage: f32 = 0.00001,
    clamp: f32 = 1,

    pub fn prepare(self: *LADiodeEnvelope, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.setChargeMs(self.charge_ms);
        self.setDecayMs(self.decay_ms);
        self.reset();
    }

    pub fn reset(self: *LADiodeEnvelope) void {
        self.voltage = 0;
        self.gate = 0;
    }

    pub fn trigger(self: *LADiodeEnvelope, amount: f32) void {
        self.gate = @max(self.gate, limit(0, 1.6, amount));
    }

    pub fn process(self: *LADiodeEnvelope) f32 {
        if (self.gate > self.voltage) {
            const delta = self.gate - self.voltage;
            const diode_conductance = 0.35 + 0.65 * (1 - exp(-delta * 7));
            self.voltage += (self.gate - self.voltage) * self.charge_step * diode_conductance;
        } else {
            self.voltage *= self.decay_coeff;
        }
        self.gate *= self.gate_coeff;
        self.voltage -= self.voltage * self.leakage;
        self.voltage = limit(0, self.clamp, self.voltage);
        if (self.voltage < 0.00001) self.voltage = 0;
        return self.voltage / self.clamp;
    }

    pub fn isActive(self: *const LADiodeEnvelope) bool {
        return self.voltage > 0.00001 or self.gate > 0.00001;
    }

    pub fn setChargeMs(self: *LADiodeEnvelope, ms: f32) void {
        self.charge_ms = limit(0.005, 25, ms);
        self.charge_step = 1 - self.coeffFromMs(self.charge_ms);
    }

    pub fn setDecayMs(self: *LADiodeEnvelope, ms: f32) void {
        self.decay_ms = limit(1, 8000, ms);
        self.decay_coeff = self.coeffFromMs(self.decay_ms);
    }

    pub fn setGateMs(self: *LADiodeEnvelope, ms: f32) void {
        self.gate_coeff = self.coeffFromMs(limit(0.01, 12, ms));
    }

    pub fn setLeakage(self: *LADiodeEnvelope, amount: f32) void {
        self.leakage = limit(0, 0.02, amount);
    }

    pub fn setClamp(self: *LADiodeEnvelope, amount: f32) void {
        self.clamp = limit(0.25, 1.6, amount);
    }

    pub fn coeffFromMs(self: *const LADiodeEnvelope, ms: f32) f32 {
        return exp(-1 / @as(f32, @floatCast(self.sample_rate * @as(f64, ms) * 0.001)));
    }
};

pub const LAOTAStage = struct {
    sample_rate: f64 = 44100,
    drive: f32 = 2,
    bias: f32 = 0,
    last_out: f32 = 0,

    pub fn prepare(self: *LAOTAStage, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.reset();
    }

    pub fn reset(self: *LAOTAStage) void {
        self.last_out = 0;
    }

    pub fn setDrive(self: *LAOTAStage, amount: f32) void {
        self.drive = limit(0.2, 24, amount);
    }

    pub fn setBias(self: *LAOTAStage, amount: f32) void {
        self.bias = limit(-0.35, 0.35, amount);
    }

    pub fn process(self: *LAOTAStage, input: f32, cv: f32, supply_scale: f32) f32 {
        const limited_supply = limit(0.7, 1.05, supply_scale);
        const vca = limit(0, 1.4, cv) * limited_supply;
        var y: f32 = tanh((input + self.bias * 0.08) * self.drive * (0.7 + vca));
        const max_delta = limit(0.01, 0.25, (0.055 + vca * 0.08) * limited_supply);
        y = limit(self.last_out - max_delta, self.last_out + max_delta, y);
        self.last_out = y;
        return y * vca;
    }
};

pub const LATwinTResonator = struct {
    sample_rate: f64 = 44100,
    z1: f32 = 0,
    z2: f32 = 0,

    pub fn prepare(self: *LATwinTResonator, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.reset();
    }

    pub fn reset(self: *LATwinTResonator) void {
        self.z1 = 0;
        self.z2 = 0;
    }

    pub fn process(self: *LATwinTResonator, excite: f32, freq_hz: f32, decay_ms: f32, feedback: f32, supply_scale: f32) f32 {
        const freq = limit(20, @as(f32, @floatCast(self.sample_rate)) * 0.33, freq_hz);
        const decay_seconds = limit(0.01, 8, decay_ms * 0.001);
        const r = exp(-1 / (@as(f32, @floatCast(self.sample_rate)) * decay_seconds));
        const w = tau * freq / @as(f32, @floatCast(self.sample_rate));
        var y: f32 = excite + 2 * r * cos(w) * self.z1 - r * r * self.z2;
        y += tanh(self.z1 * 1.8) * limit(0, 0.24, feedback) * supply_scale;
        y = limit(-8, 8, y);
        self.z2 = self.z1;
        self.z1 = y;
        return tanh(y * 0.55);
    }
};

pub const LABassVoice = struct {
    sample_rate: f64 = 44100,
    amp_env: LADiodeEnvelope = .{},
    pitch_env: LADiodeEnvelope = .{},
    click_env: LADiodeEnvelope = .{},
    resonator: LATwinTResonator = .{},
    tone: OnePoleLPF = .{},
    ota: LAOTAStage = .{},
    noise: Random = .{ .seed = 1 },
    supply_scale: f32 = 1,
    trigger_impulse: f32 = 0,
    base_hz: f32 = 48,
    pitch_sweep_hz: f32 = 82,
    decay_ms: f32 = 760,
    click_level: f32 = 0.07,
    tone_hz: f32 = 8200,
    feedback: f32 = 0.1,
    body_level: f32 = 1,
    level: f32 = 0.88,

    pub fn prepare(self: *LABassVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.amp_env.prepare(self.sample_rate);
        self.pitch_env.prepare(self.sample_rate);
        self.click_env.prepare(self.sample_rate);
        self.resonator.prepare(self.sample_rate);
        self.tone.prepare(self.sample_rate);
        self.tone.setCutoff(self.tone_hz);
        self.ota.prepare(self.sample_rate);
        self.reset();
    }

    pub fn reset(self: *LABassVoice) void {
        self.amp_env.reset();
        self.pitch_env.reset();
        self.click_env.reset();
        self.resonator.reset();
        self.tone.reset();
        self.ota.reset();
        self.trigger_impulse = 0;
    }

    pub fn trigger(self: *LABassVoice, velocity: f32, accent: f32) void {
        const amount = limit(0, 1.6, velocity * (0.82 + accent * 0.55));
        self.amp_env.trigger(amount);
        self.pitch_env.trigger(amount);
        self.click_env.trigger(amount);
        self.resonator.reset();
        self.ota.reset();
        self.trigger_impulse = amount;
    }

    pub fn processSample(self: *LABassVoice) f32 {
        if (!self.amp_env.isActive() and @abs(self.trigger_impulse) < 0.00001) return 0;
        const amp = self.amp_env.process();
        const pitch = self.pitch_env.process();
        const click = self.click_env.process();
        const supply = self.supply_scale;
        const freq = self.base_hz + self.pitch_sweep_hz * pitch * (0.88 + supply * 0.12);
        const excite = self.trigger_impulse * 0.45 + click * self.click_level * (0.6 + self.noise.float() * 0.4);
        self.trigger_impulse *= 0.18;
        var out: f32 = self.resonator.process(excite, freq, self.decay_ms * (0.85 + supply * 0.18), self.feedback, supply);
        out = self.tone.process(out);
        out = self.ota.process(out * self.body_level, amp, supply);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const LABassVoice) bool {
        return self.amp_env.isActive() or @abs(self.trigger_impulse) > 0.00001;
    }

    pub fn setSupplyScale(self: *LABassVoice, scale: f32) void {
        self.supply_scale = limit(0.7, 1.05, scale);
    }

    pub fn setTune(self: *LABassVoice, hz: f32) void {
        self.base_hz = limit(32, 90, hz);
    }

    pub fn setDecay(self: *LABassVoice, ms: f32) void {
        self.decay_ms = limit(120, 3500, ms);
        self.amp_env.setDecayMs(self.decay_ms);
    }

    pub fn setPitchSweep(self: *LABassVoice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 220, hz);
    }

    pub fn setPitchDecay(self: *LABassVoice, ms: f32) void {
        self.pitch_env.setDecayMs(limit(8, 700, ms));
    }

    pub fn setClick(self: *LABassVoice, amount: f32) void {
        self.click_level = limit(0, 0.8, amount);
    }

    pub fn setClickDecay(self: *LABassVoice, ms: f32) void {
        self.click_env.setDecayMs(limit(0.5, 40, ms));
    }

    pub fn setTone(self: *LABassVoice, hz: f32) void {
        self.tone_hz = limit(600, 14000, hz);
        self.tone.setCutoff(self.tone_hz);
    }

    pub fn setDrive(self: *LABassVoice, amount: f32) void {
        self.ota.setDrive(amount);
    }

    pub fn setBias(self: *LABassVoice, amount: f32) void {
        self.ota.setBias(amount);
    }

    pub fn setFeedback(self: *LABassVoice, amount: f32) void {
        self.feedback = limit(0, 0.24, amount);
    }

    pub fn setBodyLevel(self: *LABassVoice, amount: f32) void {
        self.body_level = limit(0.1, 2, amount);
    }

    pub fn setLeakage(self: *LABassVoice, amount: f32) void {
        self.amp_env.setLeakage(amount);
        self.pitch_env.setLeakage(amount * 0.8);
    }

    pub fn setLevel(self: *LABassVoice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }
};

pub const LASnareVoice = struct {
    sample_rate: f64 = 44100,
    body_env: LADiodeEnvelope = .{},
    noise_env: LADiodeEnvelope = .{},
    tone_a: LATwinTResonator = .{},
    tone_b: LATwinTResonator = .{},
    noise: TransistorNoise = .{},
    noise_band: SimpleBandpass = .{},
    highpass: OnePoleHPF = .{},
    ota: LAOTAStage = .{},
    supply_scale: f32 = 1,
    impulse: f32 = 0,
    body_freq_a: f32 = 180,
    body_freq_b: f32 = 310,
    body_decay_ms: f32 = 160,
    noise_decay_ms: f32 = 210,
    noise_tone_hz: f32 = 3600,
    noise_q: f32 = 0.75,
    body_level: f32 = 0.55,
    noise_level: f32 = 0.95,
    level: f32 = 0.78,

    pub fn prepare(self: *LASnareVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.body_env.prepare(self.sample_rate);
        self.noise_env.prepare(self.sample_rate);
        self.tone_a.prepare(self.sample_rate);
        self.tone_b.prepare(self.sample_rate);
        self.noise.prepare(self.sample_rate);
        self.noise_band.prepare(self.sample_rate);
        self.noise_band.setParams(self.noise_tone_hz, self.noise_q);
        self.highpass.prepare(self.sample_rate);
        self.highpass.setCutoff(120);
        self.ota.prepare(self.sample_rate);
        self.reset();
    }

    pub fn reset(self: *LASnareVoice) void {
        self.body_env.reset();
        self.noise_env.reset();
        self.tone_a.reset();
        self.tone_b.reset();
        self.noise.reset();
        self.noise_band.reset();
        self.highpass.reset();
        self.ota.reset();
        self.impulse = 0;
    }

    pub fn trigger(self: *LASnareVoice, velocity: f32, accent: f32) void {
        const amount = limit(0, 1.6, velocity * (0.78 + accent * 0.52));
        self.body_env.trigger(amount);
        self.noise_env.trigger(amount);
        self.tone_a.reset();
        self.tone_b.reset();
        self.ota.reset();
        self.impulse = amount;
    }

    pub fn processSample(self: *LASnareVoice) f32 {
        if (!self.body_env.isActive() and !self.noise_env.isActive() and self.impulse < 0.00001) return 0;
        const body_amp = self.body_env.process();
        const noise_amp = self.noise_env.process();
        const supply = self.supply_scale;
        const excite = self.impulse * 0.42;
        self.impulse *= 0.12;
        var body: f32 = self.tone_a.process(excite, self.body_freq_a, self.body_decay_ms, 0.07, supply);
        body += self.tone_b.process(excite * 0.65, self.body_freq_b, self.body_decay_ms * 0.72, 0.04, supply) * 0.78;
        var n: f32 = self.noise.process();
        n = self.noise_band.process(n);
        var out: f32 = body * body_amp * self.body_level + n * noise_amp * self.noise_level;
        out = self.highpass.process(out);
        out = self.ota.process(out, @max(body_amp, noise_amp), supply);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const LASnareVoice) bool {
        return self.body_env.isActive() or self.noise_env.isActive() or self.impulse > 0.00001;
    }

    pub fn setSupplyScale(self: *LASnareVoice, scale: f32) void {
        self.supply_scale = limit(0.7, 1.05, scale);
    }

    pub fn setTune(self: *LASnareVoice, hz: f32) void {
        self.body_freq_a = limit(120, 280, hz);
        self.body_freq_b = limit(180, 520, hz * 1.72);
    }

    pub fn setBodyDecay(self: *LASnareVoice, ms: f32) void {
        self.body_decay_ms = limit(30, 900, ms);
        self.body_env.setDecayMs(self.body_decay_ms);
    }

    pub fn setNoiseDecay(self: *LASnareVoice, ms: f32) void {
        self.noise_decay_ms = limit(30, 1300, ms);
        self.noise_env.setDecayMs(self.noise_decay_ms);
    }

    pub fn setNoiseTone(self: *LASnareVoice, hz: f32) void {
        self.noise_tone_hz = limit(900, 9000, hz);
        self.noise.setTone(self.noise_tone_hz * 1.6);
        self.noise_band.setParams(self.noise_tone_hz, self.noise_q);
    }

    pub fn setNoiseQ(self: *LASnareVoice, q: f32) void {
        self.noise_q = limit(0.2, 8, q);
        self.noise_band.setParams(self.noise_tone_hz, self.noise_q);
    }

    pub fn setNoiseDrive(self: *LASnareVoice, amount: f32) void {
        self.noise.setDrive(amount);
    }

    pub fn setNoiseDrift(self: *LASnareVoice, amount: f32) void {
        self.noise.setDrift(amount);
    }

    pub fn setBodyLevel(self: *LASnareVoice, amount: f32) void {
        self.body_level = limit(0, 1.8, amount);
    }

    pub fn setNoiseLevel(self: *LASnareVoice, amount: f32) void {
        self.noise_level = limit(0, 2, amount);
    }

    pub fn setDrive(self: *LASnareVoice, amount: f32) void {
        self.ota.setDrive(amount);
    }

    pub fn setBias(self: *LASnareVoice, amount: f32) void {
        self.ota.setBias(amount);
    }

    pub fn setLevel(self: *LASnareVoice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }
};

pub const LAHatVoice = struct {
    sample_rate: f64 = 44100,
    env: LADiodeEnvelope = .{},
    highpass: OnePoleHPF = .{},
    bandpass: SimpleBandpass = .{},
    mixer: LAOTAStage = .{},
    vca: LAOTAStage = .{},
    random: Random = .{ .seed = 1 },
    phases: [6]f32 = @splat(0),
    supply_scale: f32 = 1,
    base_hz: f32 = 515,
    spread: f32 = 0.45,
    level: f32 = 0.72,

    pub fn prepare(self: *LAHatVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.env.prepare(self.sample_rate);
        self.highpass.prepare(self.sample_rate);
        self.bandpass.prepare(self.sample_rate);
        self.highpass.setCutoff(5200);
        self.bandpass.setParams(9000, 1.1);
        self.mixer.prepare(self.sample_rate);
        self.vca.prepare(self.sample_rate);
        self.reset();
    }

    pub fn reset(self: *LAHatVoice) void {
        self.env.reset();
        self.highpass.reset();
        self.bandpass.reset();
        self.mixer.reset();
        self.vca.reset();
        @memset(&self.phases, 0);
    }

    pub fn trigger(self: *LAHatVoice, velocity: f32, accent: f32) void {
        self.env.trigger(limit(0, 1.6, velocity * (0.8 + accent * 0.45)));
        for (&self.phases) |*phase| {
            phase.* = self.random.float();
        }
    }

    pub fn processSample(self: *LAHatVoice) f32 {
        if (!self.env.isActive()) return 0;
        const amp = self.env.process();
        var out: f32 = self.oscillatorBank();
        out = self.mixer.process(out, 0.8, self.supply_scale);
        out = self.highpass.process(out);
        out = self.bandpass.process(out);
        out = self.vca.process(out, amp, self.supply_scale);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const LAHatVoice) bool {
        return self.env.isActive();
    }

    pub fn setSupplyScale(self: *LAHatVoice, scale: f32) void {
        self.supply_scale = limit(0.7, 1.05, scale);
    }

    pub fn setDecay(self: *LAHatVoice, ms: f32) void {
        self.env.setDecayMs(limit(8, 1600, ms));
    }

    pub fn setMetalBase(self: *LAHatVoice, hz: f32) void {
        self.base_hz = limit(220, 1800, hz);
    }

    pub fn setSpread(self: *LAHatVoice, amount: f32) void {
        self.spread = limit(0, 1, amount);
    }

    pub fn setHighpass(self: *LAHatVoice, hz: f32) void {
        self.highpass.setCutoff(limit(1800, 16000, hz));
    }

    pub fn setBandpass(self: *LAHatVoice, hz: f32, q: f32) void {
        self.bandpass.setParams(limit(2500, 16000, hz), limit(0.2, 8, q));
    }

    pub fn setDrive(self: *LAHatVoice, amount: f32) void {
        self.mixer.setDrive(amount);
        self.vca.setDrive(amount * 0.72);
    }

    pub fn setBias(self: *LAHatVoice, amount: f32) void {
        self.mixer.setBias(amount);
    }

    pub fn setLevel(self: *LAHatVoice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }

    pub fn oscillatorBank(self: *LAHatVoice) f32 {
        const ratios: [6]f32 = .{ 1, 1.447, 1.617, 1.926, 2.502, 2.663 };
        var out: f32 = 0;
        for (0..self.phases.len) |i| {
            const spread_mul = 1 + self.spread * (fl(i) - 2.5) * 0.03;
            self.phases[i] += self.base_hz * ratios[i] * spread_mul / @as(f32, @floatCast(self.sample_rate));
            if (self.phases[i] >= 1) self.phases[i] -= @floor(self.phases[i]);
            out += @as(f32, if (self.phases[i] < 0.5) 1 else -1);
        }
        return out / fl(self.phases.len);
    }
};

pub const LACymbalVoice = struct {
    sample_rate: f64 = 44100,
    env: LADiodeEnvelope = .{},
    snap_env: LADiodeEnvelope = .{},
    highpass: OnePoleHPF = .{},
    bandpass: SimpleBandpass = .{},
    lowpass: OnePoleLPF = .{},
    mixer: LAOTAStage = .{},
    vca: LAOTAStage = .{},
    random: Random = .{ .seed = 1 },
    phases: [6]f32 = @splat(0),
    supply_scale: f32 = 1,
    base_hz: f32 = 260,
    decay_ms: f32 = 1600,
    snap_decay_ms: f32 = 8,
    spread: f32 = 0.62,
    brightness: f32 = 0.68,
    snap_amount: f32 = 0.6,
    timbre_motion: f32 = 0.46,
    level: f32 = 0.7,

    pub fn prepare(self: *LACymbalVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.env.prepare(self.sample_rate);
        self.snap_env.prepare(self.sample_rate);
        self.snap_env.setChargeMs(0.005);
        self.snap_env.setDecayMs(self.snap_decay_ms);
        self.highpass.prepare(self.sample_rate);
        self.bandpass.prepare(self.sample_rate);
        self.lowpass.prepare(self.sample_rate);
        self.highpass.setCutoff(1800);
        self.bandpass.setParams(6200, 0.85);
        self.lowpass.setCutoff(13000);
        self.mixer.prepare(self.sample_rate);
        self.vca.prepare(self.sample_rate);
        self.reset();
    }

    pub fn reset(self: *LACymbalVoice) void {
        self.env.reset();
        self.snap_env.reset();
        self.highpass.reset();
        self.bandpass.reset();
        self.lowpass.reset();
        self.mixer.reset();
        self.vca.reset();
        @memset(&self.phases, 0);
    }

    pub fn trigger(self: *LACymbalVoice, velocity: f32, accent: f32) void {
        self.env.trigger(limit(0, 1.6, velocity * (0.78 + accent * 0.48)));
        self.snap_env.trigger(limit(0, 1.6, velocity * (0.7 + accent * 0.36 + self.snap_amount * 0.32)));
        for (&self.phases) |*phase| {
            phase.* = self.random.float();
        }
    }

    pub fn processSample(self: *LACymbalVoice) f32 {
        if (!self.env.isActive() and !self.snap_env.isActive()) return 0;
        const amp = self.env.process();
        const snap = self.snap_env.process();
        var out: f32 = self.oscillatorBank(snap);
        out += (self.random.float() * 2 - 1) * snap * self.snap_amount * (0.07 + self.brightness * 0.12);
        out = self.mixer.process(out, 0.95, self.supply_scale);
        out = self.highpass.process(out);
        out = self.bandpass.process(out);
        out = self.lowpass.process(out);
        out = self.vca.process(out, amp + snap * self.snap_amount * 0.3, self.supply_scale);
        return limit(-1.5, 1.5, out * self.level);
    }

    pub fn isActive(self: *const LACymbalVoice) bool {
        return self.env.isActive() or self.snap_env.isActive();
    }

    pub fn setSupplyScale(self: *LACymbalVoice, scale: f32) void {
        self.supply_scale = limit(0.7, 1.05, scale);
    }

    pub fn setDecay(self: *LACymbalVoice, ms: f32) void {
        self.decay_ms = limit(25, 12000, ms);
        self.snap_decay_ms = limit(2.5, 34, 4.5 + @sqrt(self.decay_ms) * 0.14 - self.snap_amount * 2);
        self.env.setDecayMs(self.decay_ms);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setMetalBase(self: *LACymbalVoice, hz: f32) void {
        self.base_hz = limit(120, 1200, hz);
    }

    pub fn setSpread(self: *LACymbalVoice, amount: f32) void {
        self.spread = limit(0, 1, amount);
    }

    pub fn setBrightness(self: *LACymbalVoice, amount: f32) void {
        self.brightness = limit(0, 1, amount);
        self.lowpass.setCutoff(5000 + self.brightness * 11000);
    }

    pub fn setSnap(self: *LACymbalVoice, amount: f32) void {
        self.snap_amount = limit(0, 1, amount);
        self.snap_decay_ms = limit(2.5, 34, 4.5 + @sqrt(self.decay_ms) * 0.14 - self.snap_amount * 2);
        self.snap_env.setDecayMs(self.snap_decay_ms);
    }

    pub fn setTimbreMotion(self: *LACymbalVoice, amount: f32) void {
        self.timbre_motion = limit(0, 1, amount);
    }

    pub fn setHighpass(self: *LACymbalVoice, hz: f32) void {
        self.highpass.setCutoff(limit(500, 12000, hz));
    }

    pub fn setBandpass(self: *LACymbalVoice, hz: f32, q: f32) void {
        self.bandpass.setParams(limit(1200, 14000, hz), limit(0.2, 8, q));
    }

    pub fn setDrive(self: *LACymbalVoice, amount: f32) void {
        self.mixer.setDrive(amount);
        self.vca.setDrive(amount * 0.7);
    }

    pub fn setBias(self: *LACymbalVoice, amount: f32) void {
        self.mixer.setBias(amount);
    }

    pub fn setLevel(self: *LACymbalVoice, amount: f32) void {
        self.level = limit(0, 2, amount);
    }

    pub fn oscillatorBank(self: *LACymbalVoice, snap: f32) f32 {
        const ratios: [6]f32 = .{ 1, 1.342, 1.617, 1.926, 2.21, 2.663 };
        var out: f32 = 0;
        const motion = snap * self.timbre_motion;
        for (0..self.phases.len) |i| {
            const partial = fl(i);
            const spread_mul = 1 + self.spread * (partial - 2.5) * 0.045;
            const strike_bend = 1 + motion * (0.1 + partial * 0.04);
            self.phases[i] += self.base_hz * ratios[i] * spread_mul * strike_bend / @as(f32, @floatCast(self.sample_rate));
            if (self.phases[i] >= 1) self.phases[i] -= @floor(self.phases[i]);
            const pulse_width = limit(0.34, 0.66, 0.5 + @as(f32, if (@as(i32, @intCast(i)) & 1 == 0) 1 else -1) * motion * 0.1);
            const square = @as(f32, if (self.phases[i] < pulse_width) 1 else -1);
            out += tanh(square * (1.25 + self.brightness * 1.9 + motion * 2.1)) * (1 + snap * self.snap_amount * partial * 0.028);
        }
        return out / fl(self.phases.len);
    }
};
