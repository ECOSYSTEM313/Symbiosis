//! VAMPYRE, a kick drum on a low-pass gate.
//! Ported from github.com/deastrobooking/VAMPYRE.
const std = @import("std");
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const pow = math.pow;
const tanh = math.tanh;
const clamp01 = math.clamp01;
const coefficientFromSeconds = math.coefficientFromSeconds;
const wrapPhase = math.wrapPhase;
const sin = math.sin;
const tan = math.tan;
const Self = @This();

pub const Parameters = struct {
    base_frequency_hz: f64 = 62,
    pitch_sweep_hz: f64 = 115,
    oscillator_model: i32 = 0,
    head_tension: f64 = 0.72,
    drum_size: f64 = 0.58,
    beater_hardness: f64 = 0.7,
    shell_depth: f64 = 0.56,
    click_level: f64 = 0.32,
    punch_level: f64 = 0.62,
    sub_level: f64 = 0.22,
    sub_decay: f64 = 0.7,
    snap_level: f64 = 0.16,
    rattle_level: f64 = 0.1,
    rattle_decay: f64 = 0.24,
    rattle_tone: f64 = 0.36,
    drive: f64 = 0.34,
    saturation: f64 = 0.28,
    filter_cutoff: f64 = 0.46,
    filter_resonance: f64 = 0.66,
    compression: f64 = 0.24,
    feedback: f64 = 0.16,
    attack: f64 = 0.0012,
    decay: f64 = 0.72,
    release: f64 = 0.28,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "oscillator_model", .name = "MODEL", .labels = &.{ "101 LPG", "292 Bong", "259 Fold", "Pulse Ring" }, .initial = 0 },
    .{ .field = "base_frequency_hz", .name = "TUNE", .min = 24, .max = 128, .initial = 62, .per = 1, .log = true },
    .{ .field = "pitch_sweep_hz", .name = "DROP", .min = 0, .max = 280, .initial = 115, .per = 1 },
    share("head_tension", "CURVE", 72),
    share("drum_size", "SIZE", 58),
    share("beater_hardness", "HARD", 70),
    share("shell_depth", "WOOD", 56),
    share("click_level", "TICK", 32),
    share("punch_level", "RING", 62),
    share("sub_level", "SUB", 22),
    .{ .field = "sub_decay", .name = "SUB DEC", .min = 35, .max = 3500, .initial = 700, .per = 1000, .log = true },
    share("snap_level", "DUST", 16),
    share("rattle_level", "GRAIN", 10),
    .{ .field = "rattle_decay", .name = "LAG", .min = 15, .max = 2000, .initial = 240, .per = 1000, .log = true },
    share("rattle_tone", "STRIKE", 36),
    share("drive", "DRIVE", 34),
    share("saturation", "FOLD", 28),
    share("filter_cutoff", "OPEN", 46),
    share("filter_resonance", "RESO", 66),
    share("compression", "SQUASH", 24),
    share("feedback", "FEEDBACK", 16),
    .{ .field = "attack", .name = "ATTACK", .min = 5, .max = 500, .initial = 12, .per = 10000, .digits = 1, .log = true },
    .{ .field = "decay", .name = "DECAY", .min = 50, .max = 2500, .initial = 720, .per = 1000, .log = true },
    .{ .field = "release", .name = "MEMORY", .min = 10, .max = 1500, .initial = 280, .per = 1000, .log = true },
    share("output_gain", "OUTPUT", 82),
};

const VactrolEnvelope = struct {
    sample_rate: f64 = 44100,
    lamp: f64 = 0,
    conductance: f64 = 0,
    lamp_decay_coeff: f64 = 0,
    attack_coeff: f64 = 0,
    decay_coeff: f64 = 0,
    response_curve: f64 = 2.2,
    memory_bleed: f64 = 0.0000005,

    pub fn prepare(self: *VactrolEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.configure(0.001, 0.7, 0.7, 0.25);
        self.reset();
    }

    pub fn reset(self: *VactrolEnvelope) void {
        self.lamp = 0;
        self.conductance = 0;
    }

    fn configure(self: *VactrolEnvelope, attack_seconds: f64, decay_seconds: f64, response: f64, memory: f64) void {
        const attack = limit(0.00005, 0.08, attack_seconds);
        const decay = limit(0.025, 5, decay_seconds);
        const lag_memory = clamp01(memory);
        self.lamp_decay_coeff = coefficientFromSeconds(0.0012 + attack * 0.35, self.sample_rate);
        self.attack_coeff = coefficientFromSeconds(attack, self.sample_rate);
        self.decay_coeff = coefficientFromSeconds(decay * (1 + lag_memory * 0.55), self.sample_rate);
        self.response_curve = 1.05 + clamp01(response) * 3.25;
        self.memory_bleed = 0.00000015 + (1 - lag_memory) * 0.0000012;
    }

    pub fn trigger(self: *VactrolEnvelope, intensity: f64) void {
        const limited_intensity = limit(0, 1.5, intensity);
        self.lamp = @max(self.lamp, limited_intensity);
        self.conductance = @max(self.conductance, limited_intensity * 0.035);
    }

    fn process(self: *VactrolEnvelope) f64 {
        self.lamp *= self.lamp_decay_coeff;
        if (self.lamp < 0.0000001) self.lamp = 0;
        if (self.lamp > self.conductance) {
            self.conductance = self.lamp + self.attack_coeff * (self.conductance - self.lamp);
        } else {
            self.conductance *= self.decay_coeff;
        }
        self.conductance -= self.conductance * self.memory_bleed;
        if (self.conductance < 0.0000001) self.conductance = 0;
        return pow(limit(0, 1.25, self.conductance), self.response_curve);
    }

    pub fn isActive(self: *const VactrolEnvelope) bool {
        return self.lamp > 0.0000001 or self.conductance > 0.0000001;
    }
};

const LowPassGate = struct {
    sample_rate: f64 = 44100,
    ic1eq: f64 = 0,
    ic2eq: f64 = 0,
    last_output: f64 = 0,

    pub fn prepare(self: *LowPassGate, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
    }

    pub fn reset(self: *LowPassGate) void {
        self.ic1eq = 0;
        self.ic2eq = 0;
        self.last_output = 0;
    }

    fn process(self: *LowPassGate, input: f64, cutoff_hz: f64, resonance: f64, gate: f64, feedback: f64) f64 {
        const open = limit(0, 1.25, gate);
        const cutoff = limit(18, self.sample_rate * 0.44, cutoff_hz);
        const g = tan(pi * cutoff / self.sample_rate);
        const q = 0.56 + clamp01(resonance) * 7.2;
        const k = 1 / q;
        const driven_input = tanh(input + self.last_output * clamp01(feedback) * 0.74);
        const a1 = 1 / (1 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;
        const v3 = driven_input - self.ic2eq;
        const v1 = a1 * self.ic1eq + a2 * v3;
        const v2 = self.ic2eq + a2 * self.ic1eq + a3 * v3;
        self.ic1eq = 2 * v1 - self.ic1eq;
        self.ic2eq = 2 * v2 - self.ic2eq;
        self.ic1eq = limit(-8, 8, self.ic1eq);
        self.ic2eq = limit(-8, 8, self.ic2eq);
        const low = v2;
        const ring = v1 * clamp01(resonance) * 0.28;
        const gate_gain = 0.018 + pow(open, 0.58) * 0.982;
        self.last_output = tanh((low + ring) * (0.92 + open * 0.36)) * gate_gain;
        return self.last_output;
    }

    fn hasTail(self: *const LowPassGate) bool {
        return @abs(self.ic1eq) > 0.000001 or @abs(self.ic2eq) > 0.000001 or @abs(self.last_output) > 0.000001;
    }
};

const Wavefolder = struct {
    fn process(_: *const Wavefolder, input: f64, amount: f64) f64 {
        const wet = clamp01(amount);
        if (wet <= 0.000001) return input;
        var folded: f64 = input * (1 + wet * 5.2);
        for (0..4) |_| {
            if (folded > 1) {
                folded = 2 - folded;
            } else if (folded < -1) folded = -2 - folded;
        }
        folded = sin(folded * (pi / 2.0));
        return input * (1 - wet) + folded * wet;
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
vactrol: VactrolEnvelope = .{},
lpg: LowPassGate = .{},
wavefolder: Wavefolder = .{},
pitch_envelope: f64 = 0,
click_envelope: f64 = 0,
dust_envelope: f64 = 0,
sub_envelope: f64 = 0,
strike_pulse: f64 = 0,
pitch_coeff: f64 = 0,
click_coeff: f64 = 0,
dust_coeff: f64 = 0,
sub_coeff: f64 = 0,
strike_coeff: f64 = 0,
body_phase: f64 = 0,
aux_phase: f64 = 0,
sub_phase: f64 = 0,
strike_phase: f64 = 0,
dust_low_state: f64 = 0,
transformer_state: f64 = 0,
opto_state: f64 = 0,
dc_block_x: f64 = 0,
dc_block_y: f64 = 0,
random: Random = .{ .seed = 0x313031564143544c },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.vactrol.prepare(self.sample_rate);
    self.lpg.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.vactrol.reset();
    self.lpg.reset();
    self.pitch_envelope = 0;
    self.click_envelope = 0;
    self.dust_envelope = 0;
    self.sub_envelope = 0;
    self.strike_pulse = 0;
    self.body_phase = 0;
    self.aux_phase = 0;
    self.sub_phase = 0;
    self.strike_phase = 0;
    self.dust_low_state = 0;
    self.transformer_state = 0;
    self.opto_state = 0;
    self.dc_block_x = 0;
    self.dc_block_y = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    const hardness = clamp01(self.parameters.beater_hardness);
    const vactrol_strike = self.trigger_velocity * (0.42 + hardness * 0.94);
    self.vactrol.trigger(vactrol_strike);
    self.pitch_envelope = @max(self.pitch_envelope, self.trigger_velocity * (0.72 + hardness * 0.28));
    self.click_envelope = @max(self.click_envelope, self.trigger_velocity);
    self.dust_envelope = @max(self.dust_envelope, self.trigger_velocity * (0.8 + self.parameters.snap_level * 0.3));
    self.sub_envelope = @max(self.sub_envelope, self.trigger_velocity);
    self.strike_pulse = @max(self.strike_pulse, self.trigger_velocity * (0.32 + hardness * 0.92));
    self.body_phase = 0;
    self.aux_phase = 0;
    self.sub_phase = 0;
    self.strike_phase = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const vactrol_amount = self.vactrol.process();
    self.pitch_envelope *= self.pitch_coeff;
    self.click_envelope *= self.click_coeff;
    self.dust_envelope *= self.dust_coeff;
    self.sub_envelope *= self.sub_coeff;
    self.strike_pulse *= self.strike_coeff;
    if (self.pitch_envelope < 0.0000001) self.pitch_envelope = 0;
    if (self.click_envelope < 0.0000001) self.click_envelope = 0;
    if (self.dust_envelope < 0.0000001) self.dust_envelope = 0;
    if (self.sub_envelope < 0.0000001) self.sub_envelope = 0;
    if (self.strike_pulse < 0.0000001) self.strike_pulse = 0;
    const source_active = self.vactrol.isActive() or self.pitch_envelope > 0 or self.click_envelope > 0 or self.dust_envelope > 0 or self.sub_envelope > 0 or self.strike_pulse > 0;
    if (!source_active and !self.hasCircuitTail()) return 0;
    const vactrol_jitter = 1 + (self.random.float() * 2 - 1) * self.parameters.rattle_level * (0.004 + self.dust_envelope * 0.022);
    const gate = limit(0, 1.25, vactrol_amount * vactrol_jitter);
    const body: f64 = if (source_active) self.generateBody(gate, self.pitch_envelope) else 0;
    const sub: f64 = if (source_active) self.generateSub(gate, self.pitch_envelope) else 0;
    const strike: f64 = if (source_active) self.generateStrike(self.click_envelope) else 0;
    const dust: f64 = if (source_active) self.generateDust(self.dust_envelope) else 0;
    var signal: f64 = body * 0.72 + sub + strike + dust;
    signal = tanh(signal * (1 + self.parameters.drive * 2.4));
    signal = self.wavefolder.process(signal, self.parameters.saturation);
    const cutoff_base = 28 + pow(clamp01(self.parameters.filter_cutoff), 2) * 720;
    const open_sweep = gate * (260 + pow(clamp01(self.parameters.filter_cutoff), 2) * 6800);
    const strike_lift = self.strike_pulse * (1200 + self.parameters.rattle_tone * 5200);
    const cutoff_hz = cutoff_base + open_sweep + strike_lift;
    const resonance = clamp01(self.parameters.filter_resonance) * (0.64 + self.parameters.punch_level * 0.38);
    signal = self.lpg.process(signal, cutoff_hz, resonance, gate, self.parameters.feedback);
    signal = self.shapeOutput(signal);
    signal = self.opticalLimiter(signal);
    signal = self.removeDc(signal);
    return limit(-1, 1, signal * self.parameters.output_gain);
}

pub fn isActive(self: *const Self) bool {
    return self.vactrol.isActive() or self.pitch_envelope > 0.000001 or self.click_envelope > 0.000001 or self.dust_envelope > 0.000001 or self.sub_envelope > 0.000001 or self.strike_pulse > 0.000001 or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const hardness = clamp01(self.parameters.beater_hardness);
    const size = clamp01(self.parameters.drum_size);
    const response = clamp01(self.parameters.head_tension);
    const cell_memory = clamp01(self.parameters.release);
    const decay_seconds = limit(0.045, 4, self.parameters.decay * (0.82 + cell_memory * 0.64) + self.parameters.sub_decay * 0.18);
    self.vactrol.configure(self.parameters.attack, decay_seconds, response, cell_memory);
    self.pitch_coeff = coefficientFromSeconds(0.012 + (1 - hardness) * 0.055 + size * 0.035, self.sample_rate);
    self.click_coeff = coefficientFromSeconds(0.0012 + (1 - hardness) * 0.01 + self.parameters.click_level * 0.004, self.sample_rate);
    self.dust_coeff = coefficientFromSeconds(0.006 + self.parameters.snap_level * 0.034 + self.parameters.rattle_decay * 0.09, self.sample_rate);
    self.sub_coeff = coefficientFromSeconds(limit(0.035, 3.5, self.parameters.sub_decay), self.sample_rate);
    self.strike_coeff = coefficientFromSeconds(0.0016 + (1 - hardness) * 0.012 + self.parameters.rattle_tone * 0.004, self.sample_rate);
}

fn hasCircuitTail(self: *const Self) bool {
    return self.lpg.hasTail() or @abs(self.transformer_state) > 0.000001 or self.opto_state > 0.000001 or @abs(self.dc_block_y) > 0.000001;
}

fn generateBody(self: *Self, vactrol_amount: f64, pitch_amount: f64) f64 {
    const size = clamp01(self.parameters.drum_size);
    const wood = clamp01(self.parameters.shell_depth);
    const model = limitInt(0, 3, self.parameters.oscillator_model);
    const base = limit(24, self.sample_rate * 0.18, self.parameters.base_frequency_hz * (1.11 - size * 0.26) * (0.96 + wood * 0.1));
    const sweep = self.parameters.pitch_sweep_hz * (0.36 + self.parameters.beater_hardness * 0.74) * (1.12 - size * 0.34);
    const pitch_curve = pow(clamp01(pitch_amount), 1.35);
    const frequency = limit(18, self.sample_rate * 0.2, base + sweep * pitch_curve);
    const aux_ratio = if (model == 1) 1.505 + wood * 0.13 else if (model == 2) 2.01 + self.parameters.saturation * 0.32 else 1.985 + wood * 0.08;
    self.body_phase = wrapPhase(self.body_phase + tau * frequency * self.inverse_sample_rate);
    self.aux_phase = wrapPhase(self.aux_phase + tau * frequency * aux_ratio * self.inverse_sample_rate);
    const sine = sin(self.body_phase);
    const aux = sin(self.aux_phase);
    const triangle = std.math.asin(sine) * (2.0 / pi);
    var body: f64 = sine;
    if (model == 0) {
        body += sin(self.body_phase * 2 + 0.18) * 0.13 * (0.4 + vactrol_amount);
        body += aux * 0.06 * (1 - size);
    } else if (model == 1) {
        body = sine * 0.78 + triangle * 0.22 + aux * (0.18 + wood * 0.16);
        body = tanh(body * (0.86 + vactrol_amount * 0.35));
    } else if (model == 2) {
        const complex = sine + aux * (0.25 + self.parameters.saturation * 0.25);
        body = self.wavefolder.process(complex, 0.32 + self.parameters.saturation * 0.52);
        body += triangle * 0.12;
    } else {
        const pulse = tanh(sine * (2.4 + self.parameters.beater_hardness * 2.6));
        body = sine * 0.45 + pulse * 0.35 + aux * 0.18;
        body += sin(self.body_phase * 0.5 + pitch_curve) * 0.04;
    }
    const bloom = pow(limit(0, 1.25, vactrol_amount), 0.72);
    return body * bloom * (0.48 + self.parameters.punch_level * 0.38);
}

fn generateStrike(self: *Self, click_amount: f64) f64 {
    if (click_amount <= 0 and self.strike_pulse <= 0) return 0;
    const strike_frequency = 650 + self.parameters.rattle_tone * 6400 + self.parameters.beater_hardness * 1800;
    self.strike_phase = wrapPhase(self.strike_phase + tau * strike_frequency * self.inverse_sample_rate);
    const noise = self.random.float() * 2 - 1;
    const tick = (sin(self.strike_phase) * 0.74 + noise * 0.26) * click_amount * self.parameters.click_level * (0.3 + self.parameters.beater_hardness * 0.82);
    const pulse = self.strike_pulse * self.parameters.punch_level * (0.42 + self.parameters.beater_hardness * 0.58);
    return tick * 0.38 + pulse * 0.5;
}

fn generateDust(self: *Self, dust_amount: f64) f64 {
    if (dust_amount <= 0) return 0;
    const noise = self.random.float() * 2 - 1;
    const low_coeff = 0.72 + clamp01(self.parameters.rattle_tone) * 0.22;
    self.dust_low_state = self.dust_low_state * low_coeff + noise * (1 - low_coeff);
    const high = noise - self.dust_low_state;
    const tick_dust = high * self.parameters.snap_level * 0.22;
    const vactrol_grain = self.dust_low_state * self.parameters.rattle_level * 0.15;
    return (tick_dust + vactrol_grain) * dust_amount;
}

fn generateSub(self: *Self, vactrol_amount: f64, pitch_amount: f64) f64 {
    if (self.parameters.sub_level <= 0.000001 or self.sub_envelope <= 0.000001) return 0;
    const base = limit(16, self.sample_rate * 0.12, self.parameters.base_frequency_hz * 0.5 + self.parameters.pitch_sweep_hz * pitch_amount * 0.025);
    self.sub_phase = wrapPhase(self.sub_phase + tau * base * self.inverse_sample_rate);
    const sine = sin(self.sub_phase);
    const shaped = sine + sin(self.sub_phase * 2) * 0.045;
    const amount = pow(clamp01(self.parameters.sub_level), 1.5);
    const gate = pow(limit(0, 1.25, vactrol_amount), 0.54);
    return shaped * self.sub_envelope * amount * gate * 0.52;
}

fn shapeOutput(self: *Self, input: f64) f64 {
    self.transformer_state = self.transformer_state * 0.965 + input * 0.035;
    var signal: f64 = input + self.transformer_state * (0.1 + self.parameters.drive * 0.18);
    signal = tanh(signal * (1 + self.parameters.drive * 1.6));
    const asymmetry = signal * signal * (0.018 + self.parameters.saturation * 0.055);
    return signal + asymmetry;
}

fn opticalLimiter(self: *Self, input: f64) f64 {
    const sidechain = @abs(input);
    const attack_coeff = coefficientFromSeconds(0.006, self.sample_rate);
    const release_coeff = coefficientFromSeconds(0.18 + self.parameters.release * 0.12, self.sample_rate);
    const coeff = if (sidechain > self.opto_state) attack_coeff else release_coeff;
    self.opto_state = coeff * self.opto_state + (1 - coeff) * sidechain;
    const reduction = 1 / (1 + self.opto_state * self.parameters.compression * 7.5);
    return input * reduction;
}

fn removeDc(self: *Self, input: f64) f64 {
    const output = input - self.dc_block_x + 0.995 * self.dc_block_y;
    self.dc_block_x = input;
    self.dc_block_y = output;
    return output;
}
