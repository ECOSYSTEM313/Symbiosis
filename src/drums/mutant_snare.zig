//! Mutant Snare, a snare drum with modelled heads, shell and wires.
//! Ported from github.com/deastrobooking/Snare.
const std = @import("std");
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const fl = math.fl;
const int = math.int;
const tanh = math.tanh;
const clamp01 = math.clamp01;
const exp = math.exp;
const sin = math.sin;
const Self = @This();

pub const Parameters = struct {
    snare_model: i32 = 1,
    fundamental_hz: f64 = 185,
    head_tension: f64 = 0.68,
    shell_depth: f64 = 0.55,
    shell_material: f64 = 0.45,
    head_type: f64 = 0.35,
    snare_strainer: f64 = 0.64,
    snare_sensitivity: f64 = 0.72,
    wire_tone: f64 = 0.58,
    stick_hardness: f64 = 0.56,
    impact_level: f64 = 0.36,
    body_level: f64 = 0.66,
    wire_level: f64 = 0.6,
    overtones: f64 = 0.28,
    preamp_gain: f64 = 0.36,
    eq_low_boost: f64 = 0.42,
    eq_mid_boost: f64 = 0.52,
    eq_high_boost: f64 = 0.58,
    saturation: f64 = 0.34,
    compression: f64 = 0.24,
    filter_freq: f64 = 0.58,
    filter_resonance: f64 = 0.3,
    attack: f64 = 0.0015,
    decay: f64 = 0.34,
    noise_decay: f64 = 0.24,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "snare_model", .name = "MODEL", .labels = &.{ "Dry 01", "Bloom 02", "Snap 03", "Future" }, .initial = 1 },
    .{ .field = "fundamental_hz", .name = "TUNE", .min = 120, .max = 320, .initial = 185, .per = 1, .log = true },
    share("head_tension", "TENSION", 68),
    share("shell_depth", "SHELL", 55),
    share("shell_material", "MATERIAL", 45),
    share("head_type", "HEAD", 35),
    share("snare_strainer", "STRAINER", 64),
    share("snare_sensitivity", "SENSE", 72),
    share("wire_tone", "WIRE TN", 58),
    share("stick_hardness", "STICK", 56),
    share("impact_level", "IMPACT", 36),
    share("body_level", "BODY", 66),
    share("wire_level", "WIRES", 60),
    share("overtones", "OVERTONE", 28),
    share("preamp_gain", "PREAMP", 36),
    share("eq_low_boost", "LOW", 42),
    share("eq_mid_boost", "MID", 52),
    share("eq_high_boost", "HIGH", 58),
    share("saturation", "SATURATE", 34),
    share("compression", "COMP", 24),
    share("filter_freq", "CUTOFF", 58),
    share("filter_resonance", "RESO", 30),
    .{ .field = "attack", .name = "ATTACK", .min = 5, .max = 500, .initial = 15, .per = 10000, .digits = 1, .log = true },
    .{ .field = "decay", .name = "DECAY", .min = 50, .max = 2500, .initial = 340, .per = 1000, .log = true },
    .{ .field = "noise_decay", .name = "NOISE DC", .min = 12, .max = 1800, .initial = 240, .per = 1000, .log = true },
    share("output_gain", "OUTPUT", 82),
};

const RcEnvelope = struct {
    sample_rate: f64 = 44100,
    capacitor_voltage: f64 = 0,
    gate: f64 = 0,
    attack_seconds: f64 = 0.0005,
    decay_seconds: f64 = 0.2,
    attack_coeff: f64 = 0,
    decay_coeff: f64 = 0,
    leakage: f64 = 0.000002,
    clamp: f64 = 1.5,

    pub fn prepare(self: *RcEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.setAttackSeconds(self.attack_seconds);
        self.setDecaySeconds(self.decay_seconds);
        self.reset();
    }

    pub fn reset(self: *RcEnvelope) void {
        self.capacitor_voltage = 0;
        self.gate = 0;
    }

    pub fn trigger(self: *RcEnvelope, amount: f64) void {
        self.gate = limit(0, 1.5, amount);
    }

    fn setAttackSeconds(self: *RcEnvelope, seconds: f64) void {
        self.attack_seconds = limit(0.00001, 0.1, seconds);
        self.attack_coeff = self.coeffFromSeconds(self.attack_seconds);
    }

    fn setDecaySeconds(self: *RcEnvelope, seconds: f64) void {
        self.decay_seconds = limit(0.0001, 8, seconds);
        self.decay_coeff = self.coeffFromSeconds(self.decay_seconds);
    }

    fn process(self: *RcEnvelope) f64 {
        if (self.gate > self.capacitor_voltage) {
            self.capacitor_voltage = self.gate + self.attack_coeff * (self.capacitor_voltage - self.gate);
        } else {
            self.capacitor_voltage *= self.decay_coeff;
        }
        self.gate *= 0.01;
        self.capacitor_voltage -= self.leakage * self.capacitor_voltage;
        self.capacitor_voltage = limit(0, self.clamp, self.capacitor_voltage);
        if (self.capacitor_voltage < 0.000001) self.capacitor_voltage = 0;
        return self.capacitor_voltage;
    }

    pub fn isActive(self: *const RcEnvelope) bool {
        return self.capacitor_voltage > 0.000001 or self.gate > 0.000001;
    }

    fn coeffFromSeconds(self: *const RcEnvelope, seconds: f64) f64 {
        return exp(-1 / (self.sample_rate * @max(0.00001, seconds)));
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
amp_envelope: RcEnvelope = .{},
pitch_envelope: RcEnvelope = .{},
body_envelope: RcEnvelope = .{},
noise_envelope: RcEnvelope = .{},
impact_envelope: RcEnvelope = .{},
top_head_phase: f64 = 0,
bottom_head_phase: f64 = 0,
top_head_freq: f64 = 190,
bottom_head_freq: f64 = 235,
shell_modes: [4]f64 = .{ 190, 323, 437, 589 },
shell_phases: [4]f64 = @splat(0),
snare_bounce_state: f64 = 0,
wire_low1: f64 = 0,
wire_band1: f64 = 0,
wire_low2: f64 = 0,
wire_band2: f64 = 0,
impact_highpass_state: f64 = 0,
stick_highpass_state: f64 = 0,
brown_noise_state: f64 = 0,
top_head_buffer: [1024]f64 = @splat(0),
bottom_head_buffer: [1024]f64 = @splat(0),
head_buffer_index: i32 = 0,
input_transformer_state: f64 = 0,
output_transformer_state: f64 = 0,
cable_state: f64 = 0,
compressor_envelope: f64 = 0,
opto_state: f64 = 0,
op_amp_last_output: f64 = 0,
eq_low_state: f64 = 0,
eq_high_state: f64 = 0,
eq_mid_low: f64 = 0,
eq_mid_band: f64 = 0,
eq_low_coeff: f64 = 0,
eq_high_coeff: f64 = 0,
eq_mid_f: f64 = 0,
eq_mid_r: f64 = 0,
state_variable_states: [3]f64 = @splat(0),
svf_f: f64 = 0,
svf_r: f64 = 0,
bbd_delay: [1024]f64 = @splat(0),
bbd_index: i32 = 0,
bbd_tail_level: f64 = 0,
lfo_phase: f64 = 0,
lfo_increment: f64 = 0,
random: Random = .{ .seed = 0x4d534e5244554d },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.amp_envelope.prepare(self.sample_rate);
    self.pitch_envelope.prepare(self.sample_rate);
    self.body_envelope.prepare(self.sample_rate);
    self.noise_envelope.prepare(self.sample_rate);
    self.impact_envelope.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.amp_envelope.reset();
    self.pitch_envelope.reset();
    self.body_envelope.reset();
    self.noise_envelope.reset();
    self.impact_envelope.reset();
    self.top_head_phase = 0;
    self.bottom_head_phase = 0;
    @memset(&self.shell_phases, 0);
    self.snare_bounce_state = 0;
    self.wire_low1 = 0;
    self.wire_band1 = 0;
    self.wire_low2 = 0;
    self.wire_band2 = 0;
    self.impact_highpass_state = 0;
    self.stick_highpass_state = 0;
    self.brown_noise_state = 0;
    @memset(&self.top_head_buffer, 0);
    @memset(&self.bottom_head_buffer, 0);
    self.head_buffer_index = 0;
    self.input_transformer_state = 0;
    self.output_transformer_state = 0;
    self.cable_state = 0;
    self.compressor_envelope = 0;
    self.opto_state = 0;
    self.op_amp_last_output = 0;
    self.eq_low_state = 0;
    self.eq_high_state = 0;
    self.eq_mid_low = 0;
    self.eq_mid_band = 0;
    @memset(&self.state_variable_states, 0);
    @memset(&self.bbd_delay, 0);
    self.bbd_index = 0;
    self.bbd_tail_level = 0;
    self.lfo_phase = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    self.amp_envelope.trigger(self.trigger_velocity);
    self.pitch_envelope.trigger(1);
    self.body_envelope.trigger(self.trigger_velocity);
    self.noise_envelope.trigger(self.trigger_velocity);
    self.impact_envelope.trigger(self.trigger_velocity);
    self.top_head_phase = 0;
    self.bottom_head_phase = 0.31;
    for (0..self.shell_phases.len) |index| {
        self.shell_phases[index] = 0.18 * fl(index);
    }
    self.snare_bounce_state = self.trigger_velocity * (0.18 + self.parameters.snare_sensitivity * 0.62);
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const amp = self.amp_envelope.process();
    const pitch = self.pitch_envelope.process();
    const body = self.body_envelope.process();
    const noise = self.noise_envelope.process();
    const impact = self.impact_envelope.process();
    const source_active = self.amp_envelope.isActive() or self.pitch_envelope.isActive() or self.body_envelope.isActive() or self.noise_envelope.isActive() or self.impact_envelope.isActive();
    if (!source_active and !self.hasCircuitTail()) return 0;
    var signal: f64 = 0;
    if (source_active) {
        const model = limitInt(0, 3, self.parameters.snare_model);
        const top_head = self.generateTopHeadModel(amp, pitch, impact);
        const bottom_head = self.generateBottomHeadModel(amp, top_head);
        const shell = self.generateShellResonance(body);
        const wires = self.generateSnareWires(top_head, bottom_head, noise);
        const hit = self.generateImpactNoise(impact);
        signal = top_head * self.parameters.body_level * machineScale(model, 0.72, 1.05, 0.9, 0.96) + bottom_head * self.parameters.body_level * machineScale(model, 0.18, 0.42, 0.28, 0.34) + shell * self.parameters.body_level * machineScale(model, 0.1, 0.22, 0.16, 0.2) + wires * machineScale(model, 0.84, 1.02, 1.14, 1.22) + hit * machineScale(model, 0.96, 0.72, 1.12, 1.08);
        signal *= (0.52 + self.trigger_velocity * 0.7) * machineScale(model, 0.92, 1.05, 1, 1.06);
    }
    signal = self.nevePreamp(signal);
    signal = self.pultecEQ(signal);
    signal = self.variableMuCompressor(signal);
    signal = self.stateVariableFilter(signal);
    signal = self.germaniumStage(signal);
    signal = self.quadEightOutput(signal);
    return limit(-1, 1, signal * self.parameters.output_gain);
}

pub fn isActive(self: *const Self) bool {
    return self.amp_envelope.isActive() or self.pitch_envelope.isActive() or self.body_envelope.isActive() or self.noise_envelope.isActive() or self.impact_envelope.isActive() or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const tension = clamp01(self.parameters.head_tension);
    const depth = clamp01(self.parameters.shell_depth);
    const material = clamp01(self.parameters.shell_material);
    const fundamental = limit(75, self.sample_rate * 0.16, self.parameters.fundamental_hz);
    const model_tuning = machineScale(model, 1.22, 0.84, 1.03, 0.94);
    const body_pitch = fundamental * model_tuning * (0.84 + tension * 0.36) * (1.08 - depth * 0.14);
    self.top_head_freq = limit(45, self.sample_rate * 0.18, body_pitch);
    self.bottom_head_freq = limit(60, self.sample_rate * 0.22, body_pitch * machineScale(model, 1.48, 1.92, 1.54, 2.1) * (0.94 + self.parameters.head_type * 0.12));
    self.shell_modes[0] = self.top_head_freq * machineScale(model, 1.01, 0.72, 0.88, 0.68) * (0.94 + depth * 0.12);
    self.shell_modes[1] = self.top_head_freq * machineScale(model, 1.55, 1.37, 1.64, 1.82) * (0.96 + material * 0.08);
    self.shell_modes[2] = self.top_head_freq * machineScale(model, 2.08, 2.26, 2.54, 2.92) * (0.94 + tension * 0.1);
    self.shell_modes[3] = self.top_head_freq * machineScale(model, 3.2, 3.64, 4.16, 4.8) * (0.9 + material * 0.14);
    const cutoff = limit(120, self.sample_rate * 0.42, 850 + 9200 * clamp01(self.parameters.filter_freq) * clamp01(self.parameters.filter_freq));
    const q = 0.7 + clamp01(self.parameters.filter_resonance) * 3.8;
    self.svf_f = limit(0.001, 1.92, 2 * sin(pi * cutoff / self.sample_rate));
    self.svf_r = 1 / q;
    self.eq_low_coeff = onePoleCoefficient(85, self.sample_rate);
    self.eq_high_coeff = onePoleCoefficient(5200 + self.parameters.eq_high_boost * 3600, self.sample_rate);
    self.eq_mid_f = limit(0.001, 1.85, 2 * sin(pi * 1050 / self.sample_rate));
    self.eq_mid_r = 1 / (0.65 + self.parameters.eq_mid_boost * 4);
    const model_decay_scale = machineScale(model, 0.42, 1.18, 0.62, 0.82);
    self.amp_envelope.setAttackSeconds(self.parameters.attack);
    self.amp_envelope.setDecaySeconds(limit(0.03, 1.65, self.parameters.decay * model_decay_scale));
    self.pitch_envelope.setAttackSeconds(0.00002);
    self.pitch_envelope.setDecaySeconds((0.006 + (1 - tension) * 0.028 + self.parameters.stick_hardness * 0.01) * machineScale(model, 0.82, 1.12, 0.74, 0.92));
    self.body_envelope.setAttackSeconds(0.00012);
    self.body_envelope.setDecaySeconds(limit(0.05, 1.9, self.parameters.decay * (0.62 + depth * 0.72) * machineScale(model, 0.5, 1.18, 0.72, 0.92)));
    self.noise_envelope.setAttackSeconds(0.00003);
    self.noise_envelope.setDecaySeconds(limit(0.018, 1.35, self.parameters.noise_decay * (0.58 + self.parameters.snare_strainer * 0.72) * machineScale(model, 0.58, 1.06, 0.74, 1.18)));
    self.impact_envelope.setAttackSeconds(0.00001);
    self.impact_envelope.setDecaySeconds((0.001 + (1 - self.parameters.stick_hardness) * 0.006 + self.parameters.impact_level * 0.003) * machineScale(model, 0.72, 1, 0.58, 0.82));
    self.lfo_increment = (0.18 + self.parameters.filter_resonance * 0.44) * machineScale(model, 0.64, 0.82, 1.1, 1.72) * self.inverse_sample_rate;
}

fn hasCircuitTail(self: *const Self) bool {
    if (@abs(self.input_transformer_state) > 0.000001 or @abs(self.op_amp_last_output) > 0.000001 or @abs(self.output_transformer_state) > 0.000001 or @abs(self.cable_state) > 0.000001 or @abs(self.eq_low_state) > 0.000001 or @abs(self.eq_high_state) > 0.000001 or @abs(self.eq_mid_low) > 0.000001 or @abs(self.eq_mid_band) > 0.000001 or self.bbd_tail_level > 0.000001 or self.opto_state > 0.000001 or self.compressor_envelope > 0.000001) return true;
    for (self.state_variable_states) |state| {
        if (@abs(state) > 0.000001) return true;
    }
    return false;
}

fn generateTopHeadModel(self: *Self, amp_amount: f64, pitch_amount: f64, impact_amount: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const sweep_depth = (0.26 + self.parameters.head_tension * 0.18 + self.parameters.stick_hardness * 0.24) * machineScale(model, 0.78, 1.18, 0.96, 1.3);
    const frequency = limit(40, self.sample_rate * 0.2, self.top_head_freq * (1 + pitch_amount * sweep_depth));
    self.top_head_phase += tau * frequency * self.inverse_sample_rate;
    if (self.top_head_phase >= tau) self.top_head_phase -= tau * @floor(self.top_head_phase / tau);
    const harmonic = clamp01(self.parameters.overtones) * (0.05 + self.parameters.head_type * 0.13) * machineScale(model, 0.45, 0.3, 0.7, 0.92);
    var head: f64 = sin(self.top_head_phase);
    head += sin(self.top_head_phase * 2 + 0.18) * harmonic;
    head += sin(self.top_head_phase * 3 + 1.1) * harmonic * 0.32;
    const initial_thump = impact_amount * sin(self.top_head_phase * 0.5 + 0.45) * (0.035 + self.parameters.stick_hardness * 0.045) * machineScale(model, 0.68, 0.86, 0.74, 0.92);
    const drive = 0.86 + self.parameters.saturation * 0.46 + impact_amount * 0.38;
    return softClip(head + initial_thump, drive) * amp_amount * (0.72 + self.parameters.head_tension * 0.2) * machineScale(model, 0.82, 1.1, 0.94, 1.02);
}

fn generateBottomHeadModel(self: *Self, amp_amount: f64, top_head: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const coupling = (0.09 + self.parameters.snare_strainer * 0.13 + self.parameters.snare_sensitivity * 0.08) * (0.86 + @abs(top_head) * 0.26) * machineScale(model, 0.58, 1.1, 0.72, 0.88);
    const frequency = limit(45, self.sample_rate * 0.24, self.bottom_head_freq * (1 + @abs(top_head) * 0.01 * machineScale(model, 0.62, 0.74, 1.04, 1.2)));
    self.bottom_head_phase += tau * frequency * self.inverse_sample_rate;
    if (self.bottom_head_phase >= tau) self.bottom_head_phase -= tau * @floor(self.bottom_head_phase / tau);
    var head: f64 = sin(self.bottom_head_phase + 0.22);
    head += sin(self.bottom_head_phase * 2 + top_head * 0.12) * 0.045 * self.parameters.overtones * machineScale(model, 0.56, 0.38, 0.78, 0.92);
    return softClip(head, 0.88 + self.parameters.saturation * 0.22) * amp_amount * coupling * machineScale(model, 0.68, 1.04, 0.82, 0.92);
}

fn generateShellResonance(self: *Self, body_amount: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const material = clamp01(self.parameters.shell_material);
    const metal_ring = machineScale(model, 0.46, 0.84, 0.74, 1.08);
    var output: f64 = 0;
    for (0..self.shell_modes.len) |index| {
        self.shell_phases[index] += tau * self.shell_modes[index] * self.inverse_sample_rate;
        if (self.shell_phases[index] >= tau) self.shell_phases[index] -= tau * @floor(self.shell_phases[index] / tau);
        const partial_gain = 0.07 / (1 + fl(index) * 0.85) * (if (@as(i32, @intCast(index)) == 0) 1 else metal_ring) * (0.48 + material * 0.54) * machineScale(model, 0.64, 0.94, 0.82, 0.98);
        output += sin(self.shell_phases[index]) * partial_gain;
    }
    return output * body_amount * self.parameters.overtones * machineScale(model, 0.58, 0.9, 0.72, 0.86);
}

fn generateSnareWires(self: *Self, top_head: f64, bottom_head: f64, noise_amount: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const strainer = clamp01(self.parameters.snare_strainer);
    const sensitivity = clamp01(self.parameters.snare_sensitivity);
    const tone = clamp01(self.parameters.wire_tone);
    const head_drive = top_head + bottom_head * 0.55;
    const threshold = (0.01 + (1 - strainer) * 0.07) * machineScale(model, 1.08, 0.82, 0.92, 0.72);
    const excess = @max(0, @abs(head_drive) - threshold);
    const wire_excitation = std.math.copysign(@as(f64, excess), head_drive) * (0.14 + sensitivity * 0.36) * machineScale(model, 0.72, 1.08, 1.16, 1.28);
    self.snare_bounce_state = self.snare_bounce_state * ((0.72 + strainer * 0.22) * machineScale(model, 0.86, 0.98, 0.82, 0.92)) + wire_excitation * (0.055 + sensitivity * 0.075);
    var raw_noise: f64 = self.whiteNoise() * machineScale(model, 0.78, 0.54, 0.86, 0.74) + self.brownNoise() * machineScale(model, 0.22, 0.46, 0.14, 0.26);
    if (model == 2) raw_noise = @floor((raw_noise * 0.5 + 0.5) * 47) / 47 * 2 - 1;
    const highpass_coeff = onePoleCoefficient(360 + tone * 1450, self.sample_rate);
    self.impact_highpass_state += (raw_noise - self.impact_highpass_state) * highpass_coeff;
    const bright_noise = raw_noise - self.impact_highpass_state;
    const base_cutoff = machineScale(model, 2800, 1800, 3300, 2400) + tone * machineScale(model, 5200, 4300, 6900, 7800);
    const envelope_cutoff = noise_amount * machineScale(model, 2800, 3800, 5200, 7600) * (0.42 + self.parameters.filter_freq * 0.58);
    const cutoff = limit(400, self.sample_rate * 0.42, base_cutoff + envelope_cutoff);
    const q = (0.82 + strainer * 3.4 + self.parameters.filter_resonance * 2.2) * machineScale(model, 0.9, 1.1, 0.96, 1.18);
    const resonated = self.processWireResonator(bright_noise + wire_excitation + self.snare_bounce_state * 0.16, cutoff, q, &self.wire_low1, &self.wire_band1);
    const upper_fizz = self.processWireResonator(bright_noise * 0.72 - wire_excitation * 0.18, limit(900, self.sample_rate * 0.44, cutoff * 1.78), q * 0.62, &self.wire_low2, &self.wire_band2);
    const texture = resonated * 0.78 + upper_fizz * 0.3 + bright_noise * (0.11 + self.parameters.stick_hardness * 0.09) + self.snare_bounce_state * 0.08;
    return softClip(texture, 0.82 + self.parameters.saturation * 0.34) * noise_amount * self.parameters.wire_level * (0.56 + sensitivity * 0.54) * machineScale(model, 0.76, 1.04, 1.12, 1.22);
}

fn generateImpactNoise(self: *Self, impact_amount: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    var noise: f64 = self.whiteNoise();
    if (model == 2) noise = @floor((noise * 0.5 + 0.5) * 55) / 55 * 2 - 1;
    self.stick_highpass_state += (noise - self.stick_highpass_state) * limit(0.05, 0.92, (0.48 + self.parameters.stick_hardness * 0.32) * machineScale(model, 1.18, 0.82, 1.34, 1.44));
    const high = noise - self.stick_highpass_state;
    const tick = high * machineScale(model, 1.18, 0.76, 1.42, 1.34) + sin(self.top_head_phase * machineScale(model, 5, 4, 6.5, 8.2)) * 0.1 * machineScale(model, 0.78, 1.12, 0.92, 1.24);
    return tick * impact_amount * self.parameters.impact_level * (0.24 + self.parameters.stick_hardness * 0.7) * machineScale(model, 0.82, 0.92, 1.12, 1.18);
}

fn processWireResonator(self: *Self, input: f64, frequency_hz: f64, q: f64, low_state: *f64, band_state: *f64) f64 {
    const frequency = limit(0.001, 1.88, 2 * sin(pi * frequency_hz * self.inverse_sample_rate));
    const damping = 1 / limit(0.25, 20, q);
    low_state.* += frequency * band_state.*;
    const high = input - low_state.* - damping * band_state.*;
    band_state.* += frequency * high;
    low_state.* = limit(-8, 8, low_state.*);
    band_state.* = limit(-8, 8, band_state.*);
    return band_state.*;
}

fn whiteNoise(self: *Self) f64 {
    return self.random.float() * 2 - 1;
}

fn brownNoise(self: *Self) f64 {
    self.brown_noise_state = self.brown_noise_state * 0.985 + self.whiteNoise() * 0.015;
    return limit(-1, 1, self.brown_noise_state * 4);
}

fn nevePreamp(self: *Self, x_in: f64) f64 {
    var x = x_in;
    const model = limitInt(0, 3, self.parameters.snare_model);
    const gain = (0.86 + self.parameters.preamp_gain * 2.65) * machineScale(model, 1.02, 0.94, 1.08, 1.14);
    const transformer = tanh(x * gain * (0.72 + self.parameters.saturation * 0.42));
    self.input_transformer_state += (transformer - self.input_transformer_state) * (0.01 + self.parameters.preamp_gain * 0.02) * machineScale(model, 1.12, 0.86, 1.04, 1.18);
    x = tanh(x * gain + self.input_transformer_state * (0.1 + self.parameters.preamp_gain * 0.13));
    return x * (0.76 + self.parameters.preamp_gain * 0.1);
}

fn pultecEQ(self: *Self, x_in: f64) f64 {
    var x = x_in;
    self.eq_low_state += (x - self.eq_low_state) * self.eq_low_coeff;
    self.eq_high_state += (x - self.eq_high_state) * self.eq_high_coeff;
    self.eq_mid_low += self.eq_mid_f * self.eq_mid_band;
    const high = x - self.eq_mid_low - self.eq_mid_r * self.eq_mid_band;
    self.eq_mid_band += self.eq_mid_f * high;
    self.eq_mid_low = limit(-8, 8, self.eq_mid_low);
    self.eq_mid_band = limit(-8, 8, self.eq_mid_band);
    const low = self.eq_low_state;
    const bright = x - self.eq_high_state;
    const mid = self.eq_mid_band;
    x += low * ((self.parameters.eq_low_boost - 0.5) * 1.15);
    x += mid * ((self.parameters.eq_mid_boost - 0.5) * 1.2);
    x += bright * ((self.parameters.eq_high_boost - 0.5) * 1.55);
    return x;
}

fn germaniumStage(self: *const Self, x: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const drive = (0.92 + self.parameters.saturation * 2.4) * machineScale(model, 1.04, 0.88, 1.12, 1.24);
    const bias = (0.01 + self.parameters.saturation * 0.034) * machineScale(model, 1.12, 0.78, 0.98, 1.3);
    const positive = softClip((x + bias) * drive, 1.25);
    const negative = softClip(bias * drive, 1.25);
    const asymmetry = tanh(x * (1.4 + self.parameters.preamp_gain * 2)) * (0.018 + self.parameters.saturation * 0.048) * machineScale(model, 1.02, 0.82, 1.14, 1.26);
    return (positive - negative) * 0.5 + x * 0.42 + asymmetry;
}

fn variableMuCompressor(self: *Self, x: f64) f64 {
    const level = @abs(x);
    const attack_coeff = exp(-self.inverse_sample_rate / 0.0065);
    const release_coeff = exp(-self.inverse_sample_rate / 0.19);
    const coeff = if (level > self.compressor_envelope) attack_coeff else release_coeff;
    self.compressor_envelope = coeff * self.compressor_envelope + (1 - coeff) * level;
    const reduction = 1 / (1 + self.compressor_envelope * self.parameters.compression * 4.4);
    const makeup = 1 + self.parameters.compression * 0.72;
    return x * reduction * makeup;
}

fn stateVariableFilter(self: *Self, x: f64) f64 {
    var low: f64 = self.state_variable_states[0];
    var band: f64 = self.state_variable_states[1];
    low += self.svf_f * band;
    var high: f64 = x - low - self.svf_r * band;
    band += self.svf_f * high;
    low = limit(-12, 12, low);
    band = limit(-12, 12, band);
    high = limit(-12, 12, high);
    self.state_variable_states[0] = low;
    self.state_variable_states[1] = band;
    self.state_variable_states[2] = high;
    const tone = clamp01(self.parameters.filter_freq);
    const low_weight = 0.24 + (1 - tone) * 0.32;
    const high_weight = 0.22 + tone * 0.54;
    const band_weight = 0.08 + self.parameters.filter_resonance * 0.2;
    return low * low_weight + band * band_weight + high * high_weight + x * 0.22;
}

fn analogBBD(self: *Self, x: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const lfo = sin(self.lfo_phase * tau);
    const modulated_delay = machineScale(model, 42, 68, 58, 96) + (1 + lfo) * (30 + self.parameters.filter_resonance * 120) * machineScale(model, 0.54, 0.78, 0.92, 1.4);
    const int_delay = int(modulated_delay);
    const frac_delay = modulated_delay - fl(int_delay);
    const read_index = self.bbd_index - int_delay & 1023;
    const delayed = self.bbd_delay[@intCast(read_index)];
    const delayed_next = self.bbd_delay[@intCast(read_index - 1 & 1023)];
    const interpolated = delayed * (1 - frac_delay) + delayed_next * frac_delay;
    const feedback = (0.035 + self.parameters.saturation * 0.035) * machineScale(model, 0.58, 0.76, 0.92, 1.38);
    const delay_input = x + interpolated * feedback;
    self.bbd_delay[@intCast(self.bbd_index)] = delay_input;
    self.bbd_tail_level = @max(@abs(delay_input), self.bbd_tail_level * 0.9985);
    self.bbd_index = self.bbd_index + 1 & 1023;
    self.lfo_phase += self.lfo_increment;
    if (self.lfo_phase >= 1) self.lfo_phase -= @floor(self.lfo_phase);
    return x + interpolated * (0.035 + self.parameters.filter_resonance * 0.085) * machineScale(model, 0.54, 0.74, 0.92, 1.34);
}

fn apiOpAmp(self: *Self, x: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const drive = (1 + self.parameters.saturation * 7.5) * machineScale(model, 0.96, 0.84, 1.22, 1.42);
    const desired = tanh(tanh(x * drive) * 2.7) * 0.86;
    const max_slew = (0.06 + (1 - self.parameters.saturation) * 0.18) * machineScale(model, 0.78, 1.18, 0.92, 0.7);
    const slew = limit(-max_slew, max_slew, desired - self.op_amp_last_output);
    self.op_amp_last_output += slew;
    return self.op_amp_last_output;
}

fn tubeMidEQ(self: *Self, x: f64) f64 {
    var low: f64 = self.eq_mid_low;
    var band: f64 = self.eq_mid_band;
    low += self.eq_mid_f * band;
    const high = x - low - 0.54 * band;
    band += self.eq_mid_f * high;
    self.eq_mid_low = limit(-8, 8, low);
    self.eq_mid_band = limit(-8, 8, band);
    const tube = tanh(band * (1.35 + self.parameters.eq_mid_boost * 1.7));
    return x + tube * (0.08 + self.parameters.eq_mid_boost * 0.22);
}

fn opticalLimiter(self: *Self, x: f64) f64 {
    const sidechain = @abs(x);
    const el_panel = sidechain * sidechain;
    const attack_coeff = exp(-self.inverse_sample_rate / 0.012);
    const release_coeff = exp(-self.inverse_sample_rate / 0.36);
    const coeff = if (el_panel > self.opto_state) attack_coeff else release_coeff;
    self.opto_state = coeff * self.opto_state + (1 - coeff) * el_panel;
    const reduction = 1 / (1 + self.opto_state * self.parameters.compression * 22);
    const makeup = tanh(1 + self.parameters.compression * 0.92);
    return x * reduction * (0.92 + makeup * 0.4);
}

fn quadEightOutput(self: *Self, x: f64) f64 {
    const model = limitInt(0, 3, self.parameters.snare_model);
    const transformer_drive = (0.88 + self.parameters.preamp_gain * 0.38 + self.parameters.saturation * 0.3) * machineScale(model, 1.02, 0.92, 1.06, 1.16);
    const saturated = tanh(x * transformer_drive);
    self.output_transformer_state += (saturated - self.output_transformer_state) * 0.055 * machineScale(model, 1.18, 0.82, 1, 1.1);
    self.cable_state += (self.output_transformer_state - self.cable_state) * (0.06 + self.parameters.eq_high_boost * 0.035) * machineScale(model, 1.12, 0.92, 1.06, 1.18);
    return self.cable_state * 0.54 + saturated * 0.46;
}

fn machineScale(model: i32, tr606: f64, tr808: f64, tr909: f64, future: f64) f64 {
    switch (limitInt(0, 3, model)) {
        1 => return tr808,
        2 => return tr909,
        3 => return future,
        else => return tr606,
    }
}

fn softClip(x: f64, drive: f64) f64 {
    return tanh(x * @max(0.01, drive));
}

fn onePoleCoefficient(frequency_hz: f64, sample_rate: f64) f64 {
    return 1 - exp(-tau * frequency_hz / @max(1000, sample_rate));
}
