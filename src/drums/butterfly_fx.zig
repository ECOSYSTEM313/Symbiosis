//! BUTTERFLY FX, arcade lasers, blasts and coins.
//! Ported from github.com/deastrobooking/BUTTERFLY-FX.
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const pi = math.pi;
const tau = math.tau;
const fl = math.fl;
const int = math.int;
const pow = math.pow;
const tanh = math.tanh;
const clamp01 = math.clamp01;
const coefficientFromSeconds = math.coefficientFromSeconds;
const exp = math.exp;
const sin = math.sin;
const Self = @This();

const ay_volume_table: [16]f64 = .{ 0, 0.004, 0.006, 0.009, 0.013, 0.02, 0.03, 0.045, 0.067, 0.101, 0.151, 0.226, 0.338, 0.506, 0.758, 1 };

pub const Parameters = struct {
    model: i32 = 0,
    tune: f64 = 86,
    sweep: f64 = 0.64,
    slf: f64 = 0.34,
    size: f64 = 0.48,
    tension: f64 = 0.62,
    material: f64 = 0.52,
    hardness: f64 = 0.66,
    click: f64 = 0.36,
    snap: f64 = 0.3,
    noise: f64 = 0.46,
    noise_decay: f64 = 0.24,
    noise_tone: f64 = 0.58,
    sub: f64 = 0.32,
    sub_decay: f64 = 0.58,
    open: f64 = 0.62,
    resonance: f64 = 0.42,
    feedback: f64 = 0.18,
    drive: f64 = 0.44,
    saturation: f64 = 0.28,
    compression: f64 = 0.34,
    decay: f64 = 0.42,
    release: f64 = 0.16,
    output: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "model", .name = "MODEL", .labels = &.{ "SN Laser", "SN Blast", "AY Coin Tom", "AY Shard" }, .initial = 0 },
    .{ .field = "tune", .name = "TUNE", .min = 24, .max = 180, .initial = 86, .per = 1, .log = true },
    share("sweep", "SWEEP", 64),
    share("slf", "MOTION", 34),
    share("size", "SIZE", 48),
    share("tension", "TENSION", 62),
    share("material", "MATERIAL", 52),
    share("hardness", "HARDNESS", 66),
    share("click", "CLICK", 36),
    share("snap", "SNAP", 30),
    share("noise", "NOISE", 46),
    .{ .field = "noise_decay", .name = "NOISE DC", .min = 8, .max = 2000, .initial = 240, .per = 1000, .log = true },
    share("noise_tone", "NOISE TN", 58),
    share("sub", "SUB", 32),
    .{ .field = "sub_decay", .name = "SUB DEC", .min = 25, .max = 3000, .initial = 580, .per = 1000, .log = true },
    share("open", "OPEN", 62),
    share("resonance", "RESO", 42),
    share("feedback", "FEEDBACK", 18),
    share("drive", "DRIVE", 44),
    share("saturation", "FOLD", 28),
    share("compression", "LIMITER", 34),
    share("decay", "DECAY", 42),
    share("release", "MEMORY", 16),
    share("output", "OUTPUT", 82),
};

const Envelope = struct {
    sample_rate: f64 = 44100,
    value: f64 = 0,
    gate: f64 = 0,
    attack_coeff: f64 = 0,
    decay_coeff: f64 = 0,
    gate_coeff: f64 = 0,

    pub fn prepare(self: *Envelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 1000) new_sample_rate else 44100;
        self.configure(0.0001, 0.15, 0.00035);
        self.reset();
    }

    pub fn reset(self: *Envelope) void {
        self.value = 0;
        self.gate = 0;
    }

    fn configure(self: *Envelope, attack_seconds: f64, decay_seconds: f64, gate_seconds: f64) void {
        self.attack_coeff = coefficientFromSeconds(attack_seconds, self.sample_rate);
        self.decay_coeff = coefficientFromSeconds(decay_seconds, self.sample_rate);
        self.gate_coeff = coefficientFromSeconds(gate_seconds, self.sample_rate);
    }

    pub fn trigger(self: *Envelope, amount: f64) void {
        self.gate = @max(self.gate, clamp(amount, 0, 1.5));
    }

    fn process(self: *Envelope) f64 {
        if (self.gate > self.value) {
            self.value = self.gate + self.attack_coeff * (self.value - self.gate);
        } else {
            self.value *= self.decay_coeff;
        }
        self.gate *= self.gate_coeff;
        if (self.value < 0.0000005) self.value = 0;
        if (self.gate < 0.0000005) self.gate = 0;
        return self.value;
    }

    pub fn isActive(self: *const Envelope) bool {
        return self.value > 0.0000005 or self.gate > 0.0000005;
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
amp_envelope: Envelope = .{},
pitch_envelope: Envelope = .{},
click_envelope: Envelope = .{},
noise_envelope: Envelope = .{},
sub_envelope: Envelope = .{},
texture_envelope: Envelope = .{},
sn_vco_phase: f64 = 0,
sn_slf_phase: f64 = 0,
ay_tone_phase_a: f64 = 0,
ay_tone_phase_b: f64 = 0,
ay_tone_phase_c: f64 = 0,
sub_phase: f64 = 0,
click_phase: f64 = 0,
white_state: u32 = 0xB17EF17D,
sn_lfsr: u32 = 0x00007fff,
ay_lfsr: u32 = 0x0001ffff,
sn_noise_phase: f64 = 0,
ay_noise_phase: f64 = 0,
held_sn_noise: f64 = 1,
held_ay_noise: f64 = 1,
noise_low_state: f64 = 0,
noise_high_state: f64 = 0,
gate_low: f64 = 0,
gate_band: f64 = 0,
gate_last_output: f64 = 0,
transformer_state: f64 = 0,
circuit_memory: f64 = 0,
limiter_state: f64 = 0,
dc_block_x: f64 = 0,
dc_block_y: f64 = 0,

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.amp_envelope.prepare(self.sample_rate);
    self.pitch_envelope.prepare(self.sample_rate);
    self.click_envelope.prepare(self.sample_rate);
    self.noise_envelope.prepare(self.sample_rate);
    self.sub_envelope.prepare(self.sample_rate);
    self.texture_envelope.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.amp_envelope.reset();
    self.pitch_envelope.reset();
    self.click_envelope.reset();
    self.noise_envelope.reset();
    self.sub_envelope.reset();
    self.texture_envelope.reset();
    self.sn_vco_phase = 0;
    self.sn_slf_phase = 0;
    self.ay_tone_phase_a = 0;
    self.ay_tone_phase_b = 0;
    self.ay_tone_phase_c = 0;
    self.sub_phase = 0;
    self.click_phase = 0;
    self.sn_lfsr = 0x00007fff;
    self.ay_lfsr = 0x0001ffff;
    self.sn_noise_phase = 0;
    self.ay_noise_phase = 0;
    self.held_sn_noise = 1;
    self.held_ay_noise = 1;
    self.noise_low_state = 0;
    self.noise_high_state = 0;
    self.gate_low = 0;
    self.gate_band = 0;
    self.gate_last_output = 0;
    self.transformer_state = 0;
    self.circuit_memory = 0;
    self.limiter_state = 0;
    self.dc_block_x = 0;
    self.dc_block_y = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = clamp(velocity, 0, 1);
    const accent = 0.18 + self.trigger_velocity * 0.82;
    const hard_accent = accent * (0.72 + clamp01(self.parameters.hardness) * 0.44);
    self.amp_envelope.trigger(accent);
    self.pitch_envelope.trigger(0.72 + clamp01(self.parameters.sweep) * 0.52);
    self.click_envelope.trigger(hard_accent);
    self.noise_envelope.trigger(accent * (0.65 + clamp01(self.parameters.noise) * 0.48));
    self.sub_envelope.trigger(accent);
    self.texture_envelope.trigger(accent * (0.5 + clamp01(self.parameters.slf) * 0.5));
    self.sn_vco_phase = 0;
    self.ay_tone_phase_a = 0;
    self.ay_tone_phase_b = 0.125;
    self.ay_tone_phase_c = 0.375;
    self.sub_phase = 0;
    self.click_phase = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const amp = self.amp_envelope.process();
    const pitch = self.pitch_envelope.process();
    const click = self.click_envelope.process();
    const noise = self.noise_envelope.process();
    const sub = self.sub_envelope.process();
    const texture = self.texture_envelope.process();
    const source_active = self.amp_envelope.isActive() or self.pitch_envelope.isActive() or self.click_envelope.isActive() or self.noise_envelope.isActive() or self.sub_envelope.isActive() or self.texture_envelope.isActive();
    if (!source_active and !self.hasCircuitTail()) return 0;
    var signal: f64 = 0;
    const model = int(clamp(fl(self.parameters.model), 0, 3));
    if (source_active) {
        if (model < 2) {
            signal = self.generateSn76477Source(amp, pitch, noise, click, sub);
        } else {
            signal = self.generateAy38910Source(amp, pitch, noise, click, sub);
        }
        const unstable_vca = 1 + (texture - 0.5) * clamp01(self.parameters.slf) * 0.08;
        signal *= unstable_vca;
    }
    const gate_amount = clamp01(amp * 0.85 + texture * 0.25 + self.parameters.open * 0.36);
    const base_cutoff = 70 + squared(clamp01(self.parameters.open)) * 9800;
    const env_cutoff = amp * (900 + 7200 * clamp01(self.parameters.material));
    const model_cutoff_lift: f64 = if (model == 3) 3200 else if (model == 1) 1200 else 0;
    const cutoff_hz = clamp(base_cutoff + env_cutoff + model_cutoff_lift, 25, self.sample_rate * 0.45);
    const mode_mix: f64 = if (model == 1) 0.58 else if (model == 3) 0.72 else 0.18;
    signal = self.processCircuit(signal);
    signal = self.processGateFilter(signal, cutoff_hz, self.parameters.resonance, gate_amount, mode_mix);
    signal = self.opticalLimiter(signal);
    signal = self.removeDc(signal);
    const out = signal * clamp01(self.parameters.output);
    return clamp(out, -1, 1);
}

pub fn isActive(self: *const Self) bool {
    return self.amp_envelope.isActive() or self.pitch_envelope.isActive() or self.click_envelope.isActive() or self.noise_envelope.isActive() or self.sub_envelope.isActive() or self.texture_envelope.isActive() or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const decay = 0.035 + squared(clamp01(self.parameters.decay)) * 1.65 + clamp01(self.parameters.release) * 0.18;
    const pitch_decay = 0.008 + squared(1 - clamp01(self.parameters.size)) * 0.055 + clamp01(self.parameters.hardness) * 0.018;
    const click_decay = 0.0007 + (1 - clamp01(self.parameters.hardness)) * 0.008 + clamp01(self.parameters.click) * 0.004;
    const noise_decay = clamp(self.parameters.noise_decay, 0.008, 2);
    const sub_decay = clamp(self.parameters.sub_decay, 0.025, 3);
    const texture_decay = 0.035 + clamp01(self.parameters.slf) * 0.26 + clamp01(self.parameters.release) * 0.24;
    self.amp_envelope.configure(0.00025 + clamp01(self.parameters.material) * 0.0014, decay, 0.00035);
    self.pitch_envelope.configure(0.00002, pitch_decay, 0.00025);
    self.click_envelope.configure(0.00001, click_decay, 0.00012);
    self.noise_envelope.configure(0.00004, noise_decay, 0.00025);
    self.sub_envelope.configure(0.00008, sub_decay, 0.00028);
    self.texture_envelope.configure(0.0005, texture_decay, 0.00042);
}

fn hasCircuitTail(self: *const Self) bool {
    return @abs(self.gate_low) > 0.000001 or @abs(self.gate_band) > 0.000001 or @abs(self.gate_last_output) > 0.000001 or @abs(self.transformer_state) > 0.000001 or @abs(self.circuit_memory) > 0.000001 or self.limiter_state > 0.000001 or @abs(self.dc_block_y) > 0.000001;
}

fn generateSn76477Source(self: *Self, amp: f64, pitch: f64, noise_amount: f64, click_amount: f64, sub_amount: f64) f64 {
    const model = self.parameters.model;
    const size = clamp01(self.parameters.size);
    const tension = clamp01(self.parameters.tension);
    const hardness = clamp01(self.parameters.hardness);
    const material = clamp01(self.parameters.material);
    const slf_frequency = 1.1 + squared(clamp01(self.parameters.slf)) * 58;
    self.sn_slf_phase = wrapUnitPhase(self.sn_slf_phase + slf_frequency * self.inverse_sample_rate);
    const slf_wave = sin(tau * self.sn_slf_phase);
    const base_frequency = clamp(self.parameters.tune * (0.78 + tension * 0.38) * (1.1 - size * 0.22), 22, self.sample_rate * 0.18);
    const sweep_hz = (34 + squared(clamp01(self.parameters.sweep)) * 520) * (0.76 + hardness * 0.82 + (1 - size) * 0.24);
    const pitch_curve = pow(clamp01(pitch), 0.62 + material * 0.35);
    const slf_mod = 1 + slf_wave * clamp01(self.parameters.slf) * @as(f64, if (model == 0) 0.045 else 0.12);
    const frequency = clamp((base_frequency + sweep_hz * pitch_curve) * slf_mod, 18, self.sample_rate * 0.22);
    self.sn_vco_phase = wrapUnitPhase(self.sn_vco_phase + frequency * self.inverse_sample_rate);
    const sine = sin(tau * self.sn_vco_phase);
    const triangle = 2 * @abs(2 * self.sn_vco_phase - 1) - 1;
    var vco: f64 = sine * (0.82 - material * 0.28) + triangle * (0.18 + material * 0.28);
    vco += sin(tau * self.sn_vco_phase * (2.01 + material * 0.17)) * amp * 0.12 * (1 - size);
    vco = tanh(vco * (1 + hardness * 0.6));
    const sn_clock = 360 + squared(clamp01(self.parameters.noise_tone)) * 14500 + noise_amount * @as(f64, if (model == 1) 7800 else 1900);
    const periodic_noise = self.processClockedSnNoise(sn_clock);
    const white = self.nextWhiteNoise();
    const raw_noise = if (model == 1) periodic_noise * 0.72 + white * 0.28 else periodic_noise * 0.36 + white * 0.64;
    const noise = self.filterNoise(raw_noise, self.parameters.noise_tone) * noise_amount * squared(clamp01(self.parameters.noise)) * @as(f64, if (model == 1) 1.16 else 0.58);
    const click = self.generateClick(click_amount) * (0.65 + hardness * 0.8);
    const sub = self.generateSub(sub_amount, pitch, base_frequency);
    const blast_bias: f64 = if (model == 1) noise_amount * 0.55 else 0;
    const body_gain: f64 = if (model == 1) 0.36 else 0.78;
    return vco * amp * body_gain + noise + click + sub + blast_bias * raw_noise * 0.14;
}

fn generateAy38910Source(self: *Self, amp: f64, pitch: f64, noise_amount: f64, click_amount: f64, sub_amount: f64) f64 {
    const shard_model = self.parameters.model == 3;
    const size = clamp01(self.parameters.size);
    const tension = clamp01(self.parameters.tension);
    const material = clamp01(self.parameters.material);
    const hardness = clamp01(self.parameters.hardness);
    const sweep_hz = (18 + squared(clamp01(self.parameters.sweep)) * @as(f64, if (shard_model) 360 else 190)) * pitch;
    const root_frequency = clamp(self.parameters.tune * (0.72 + tension * 0.42) * (1.08 - size * 0.16) + sweep_hz, 18, self.sample_rate * 0.2);
    const ratio_b = if (shard_model) 2.01 + material * 0.22 else 1.49 + material * 0.28;
    const ratio_c = if (shard_model) 3.02 + hardness * 0.35 else 2.01 + tension * 0.18;
    const square_a = advanceSquare(&self.ay_tone_phase_a, root_frequency, self.inverse_sample_rate);
    const square_b = advanceSquare(&self.ay_tone_phase_b, root_frequency * ratio_b, self.inverse_sample_rate);
    const square_c = advanceSquare(&self.ay_tone_phase_c, root_frequency * ratio_c, self.inverse_sample_rate);
    const volume_index = int(clamp(@round(amp * 15), 0, 15));
    const ay_envelope = ay_volume_table[@intCast(volume_index)];
    var tone: f64 = square_a * 0.55 + square_b * @as(f64, if (shard_model) 0.25 else 0.34) + square_c * @as(f64, if (shard_model) 0.34 else 0.18);
    if (shard_model) tone *= if (square_a * square_b > 0) 1 else -0.72;
    const noise_clock = 420 + squared(clamp01(self.parameters.noise_tone)) * @as(f64, if (shard_model) 22000 else 11000);
    const ay_noise = self.filterNoise(self.processClockedAyNoise(noise_clock), self.parameters.noise_tone);
    const noise = ay_noise * noise_amount * squared(clamp01(self.parameters.noise)) * @as(f64, if (shard_model) 0.88 else 0.44);
    const click = self.generateClick(click_amount) * @as(f64, if (shard_model) 0.68 else 0.42);
    const sub = self.generateSub(sub_amount, pitch, root_frequency);
    var mixed: f64 = tone * ay_envelope * @as(f64, if (shard_model) 0.86 else 0.96) + noise + click + sub * @as(f64, if (shard_model) 0.32 else 0.64);
    const quant_levels = if (shard_model) 10 + (1 - clamp01(self.parameters.saturation)) * 22 else 16 + (1 - clamp01(self.parameters.material)) * 28;
    mixed = @round(mixed * quant_levels) / quant_levels;
    return mixed;
}

fn generateClick(self: *Self, amount: f64) f64 {
    if (amount <= 0.000001 or self.parameters.click <= 0.000001) return 0;
    const hardness = clamp01(self.parameters.hardness);
    const frequency = 880 + hardness * 7200 + clamp01(self.parameters.snap) * 4200;
    self.click_phase = wrapUnitPhase(self.click_phase + frequency * self.inverse_sample_rate);
    const pulse: f64 = if (self.click_phase < 0.18 - hardness * 0.09) 1 else -0.58;
    const dust = self.nextWhiteNoise() * (0.18 + clamp01(self.parameters.snap) * 0.42);
    return (pulse + dust) * amount * squared(clamp01(self.parameters.click)) * 0.72;
}

fn generateSub(self: *Self, amount: f64, pitch: f64, base_frequency_hz: f64) f64 {
    if (amount <= 0.000001 or self.parameters.sub <= 0.000001) return 0;
    const frequency = clamp(base_frequency_hz * 0.5 + pitch * 18 * clamp01(self.parameters.sweep), 14, self.sample_rate * 0.12);
    self.sub_phase = wrapUnitPhase(self.sub_phase + frequency * self.inverse_sample_rate);
    const sine = sin(tau * self.sub_phase);
    const shaped = sine + sin(tau * self.sub_phase * 2) * 0.07;
    return shaped * amount * squared(clamp01(self.parameters.sub)) * 0.44;
}

fn processClockedSnNoise(self: *Self, clock_hz: f64) f64 {
    self.sn_noise_phase += clamp(clock_hz, 10, self.sample_rate * 0.45) * self.inverse_sample_rate;
    if (self.sn_noise_phase >= 1) {
        self.sn_noise_phase -= @floor(self.sn_noise_phase);
        const bit = (((self.sn_lfsr >> 0 ^ self.sn_lfsr >> 2) ^ self.sn_lfsr >> 3) ^ self.sn_lfsr >> 5) & 1;
        self.sn_lfsr = (self.sn_lfsr >> 1 | bit << 14) & 0x7fff;
        if (self.sn_lfsr == 0) self.sn_lfsr = 0x7fff;
        self.held_sn_noise = if (self.sn_lfsr & 1 != 0) 1 else -1;
    }
    return self.held_sn_noise;
}

fn processClockedAyNoise(self: *Self, clock_hz: f64) f64 {
    self.ay_noise_phase += clamp(clock_hz, 10, self.sample_rate * 0.45) * self.inverse_sample_rate;
    if (self.ay_noise_phase >= 1) {
        self.ay_noise_phase -= @floor(self.ay_noise_phase);
        const bit = (self.ay_lfsr >> 0 ^ self.ay_lfsr >> 3) & 1;
        self.ay_lfsr = (self.ay_lfsr >> 1 | bit << 16) & 0x1ffff;
        if (self.ay_lfsr == 0) self.ay_lfsr = 0x1ffff;
        self.held_ay_noise = if (self.ay_lfsr & 1 != 0) 1 else -1;
    }
    return self.held_ay_noise;
}

fn nextWhiteNoise(self: *Self) f64 {
    self.white_state ^= self.white_state << 13;
    self.white_state ^= self.white_state >> 17;
    self.white_state ^= self.white_state << 5;
    return fl(self.white_state) / 2147483648 - 1;
}

fn filterNoise(self: *Self, input: f64, tone: f64) f64 {
    const cutoff = 120 + squared(clamp01(tone)) * 13500;
    const alpha = 1 - exp(-tau * cutoff * self.inverse_sample_rate);
    self.noise_low_state += alpha * (input - self.noise_low_state);
    const high = input - self.noise_low_state;
    self.noise_high_state += 0.18 * (high - self.noise_high_state);
    return self.noise_low_state * (1 - clamp01(tone) * 0.35) + self.noise_high_state * clamp01(tone) * 0.72;
}

fn processGateFilter(self: *Self, input: f64, cutoff_hz: f64, resonance: f64, gate_amount: f64, mode_mix: f64) f64 {
    const f = clamp(2 * sin(pi * cutoff_hz * self.inverse_sample_rate), 0.0001, 1.86);
    const q = 0.48 + squared(clamp01(resonance)) * 9;
    const damping = 1 / q;
    const feedback_input = input - self.gate_last_output * clamp01(self.parameters.feedback) * 0.56;
    self.gate_low += f * self.gate_band;
    const high = feedback_input - self.gate_low - damping * self.gate_band;
    self.gate_band += f * high;
    self.gate_low = clamp(self.gate_low, -8, 8);
    self.gate_band = clamp(self.gate_band, -8, 8);
    const low = self.gate_low;
    const band = self.gate_band * (0.65 + clamp01(resonance) * 0.72);
    const filtered = low * (1 - clamp01(mode_mix)) + band * clamp01(mode_mix);
    self.gate_last_output = tanh(filtered * (0.95 + gate_amount * 0.55));
    return self.gate_last_output * (0.58 + gate_amount * 0.76);
}

fn processCircuit(self: *Self, input: f64) f64 {
    const drive = 1 + squared(clamp01(self.parameters.drive)) * 8;
    const biased = input + self.circuit_memory * (0.03 + clamp01(self.parameters.feedback) * 0.12);
    var signal: f64 = tanh(biased * drive);
    self.transformer_state = self.transformer_state * 0.992 + signal * 0.008;
    signal += self.transformer_state * (0.04 + clamp01(self.parameters.drive) * 0.18);
    const fold = clamp01(self.parameters.saturation);
    if (fold > 0.000001) {
        const folded = sin(signal * (1 + fold * 6.2));
        signal = signal * (1 - fold * 0.48) + folded * fold * 0.58;
    }
    self.circuit_memory = self.circuit_memory * (0.965 + clamp01(self.parameters.release) * 0.02) + signal * 0.035;
    return signal;
}

fn opticalLimiter(self: *Self, input: f64) f64 {
    const detector = @abs(input);
    const attack_coeff = coefficientFromSeconds(0.0035, self.sample_rate);
    const release_coeff = coefficientFromSeconds(0.12 + clamp01(self.parameters.release) * 0.18, self.sample_rate);
    const coeff = if (detector > self.limiter_state) attack_coeff else release_coeff;
    self.limiter_state = coeff * self.limiter_state + (1 - coeff) * detector;
    const gain = 1 / (1 + self.limiter_state * clamp01(self.parameters.compression) * 9);
    return tanh(input * gain * 1.24);
}

fn removeDc(self: *Self, input: f64) f64 {
    const output = input - self.dc_block_x + 0.995 * self.dc_block_y;
    self.dc_block_x = input;
    self.dc_block_y = output;
    return output;
}

fn clamp(value: f64, low: f64, high: f64) f64 {
    return @min(@max(value, low), high);
}

fn wrapUnitPhase(phase_in: f64) f64 {
    var phase = phase_in;
    if (phase >= 1) {
        phase -= @floor(phase);
    } else if (phase < 0) phase += 1 + @floor(-phase);
    return phase;
}

fn advanceSquare(phase: *f64, frequency_hz: f64, inverse_rate: f64) f64 {
    phase.* = wrapUnitPhase(phase.* + frequency_hz * inverse_rate);
    return if (phase.* < 0.5) 1 else -1;
}

fn squared(value: f64) f64 {
    return value * value;
}
