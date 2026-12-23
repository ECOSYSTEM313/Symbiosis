//! Neutron Death, a drum driven by the equations of a collapsing star.
//! Ported from github.com/deastrobooking/Neutron_Death.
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
const pow = math.pow;
const tanh = math.tanh;
const bipolarNoise = math.bipolarNoise;
const clamp01 = math.clamp01;
const coefficientFromSeconds = math.coefficientFromSeconds;
const smoothStep = math.smoothStep;
const wrapPhase = math.wrapPhase;
const exp = math.exp;
const sin = math.sin;
const cos = math.cos;
const tan = math.tan;
const Self = @This();

pub const Parameters = struct {
    collapse_model: i32 = 1,
    x_constraint: f64 = 0.48,
    y_threshold: f64 = 0.44,
    z_damping: f64 = 0.36,
    px_momentum_hz: f64 = 92,
    py_velocity: f64 = 0.46,
    pz_feedback: f64 = 0.38,
    stellar_mass: f64 = 2.8,
    heisenberg: f64 = 0.58,
    event_horizon: f64 = 0.5,
    collapse: f64 = 0.42,
    spin: f64 = 0.26,
    impact: f64 = 0.72,
    click: f64 = 0.48,
    decay: f64 = 0.62,
    noise_decay: f64 = 0.28,
    singularity: f64 = 0.38,
    noise_level: f64 = 0.32,
    tone: f64 = 0.66,
    resonance: f64 = 0.22,
    drive: f64 = 0.42,
    fold: f64 = 0.22,
    compression: f64 = 0.34,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "collapse_model", .name = "MODEL", .labels = &.{ "Stable Core", "Degenerate", "Horizon Flip", "Singularity" }, .initial = 1 },
    share("x_constraint", "X", 48),
    share("y_threshold", "Y", 44),
    share("z_damping", "Z", 36),
    .{ .field = "px_momentum_hz", .name = "PX HZ", .min = 28, .max = 360, .initial = 92, .per = 1, .log = true },
    share("py_velocity", "PY", 46),
    share("pz_feedback", "PZ", 38),
    .{ .field = "stellar_mass", .name = "MASS", .min = 4, .max = 52, .initial = 28, .per = 10, .digits = 1 },
    .{ .field = "heisenberg", .name = "HEISENBG", .min = 1, .max = 200, .initial = 58, .digits = 2, .log = true },
    share("event_horizon", "HORIZON", 50),
    share("collapse", "COLLAPSE", 42),
    share("spin", "SPIN", 26),
    share("impact", "IMPACT", 72),
    share("click", "CLICK", 48),
    .{ .field = "decay", .name = "DECAY", .min = 20, .max = 1000, .initial = 620, .per = 1000, .log = true },
    .{ .field = "noise_decay", .name = "NOISE DC", .min = 4, .max = 1000, .initial = 280, .per = 1000, .log = true },
    share("singularity", "SINGULAR", 38),
    share("noise_level", "NOISE", 32),
    share("tone", "TONE", 66),
    share("resonance", "RESO", 22),
    share("drive", "DRIVE", 42),
    share("fold", "FOLD", 22),
    share("compression", "COMP", 34),
    share("output_gain", "OUTPUT", 82),
};

const DecayEnvelope = struct {
    sample_rate: f64 = 44100,
    value: f64 = 0,
    gate: f64 = 0,
    gate_coeff: f64 = 0,
    attack_coeff: f64 = 0,
    decay_coeff: f64 = 0,
    curve: f64 = 1,

    pub fn prepare(self: *DecayEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.configure(0.0005, 0.25, 0);
        self.reset();
    }

    pub fn reset(self: *DecayEnvelope) void {
        self.value = 0;
        self.gate = 0;
    }

    fn configure(self: *DecayEnvelope, attack_seconds: f64, decay_seconds: f64, curve_amount: f64) void {
        const attack = limit(0.00002, 0.05, attack_seconds);
        const decay = limit(0.001, 4, decay_seconds);
        self.gate_coeff = coefficientFromSeconds(0.00035 + attack * 0.42, self.sample_rate);
        self.attack_coeff = coefficientFromSeconds(attack, self.sample_rate);
        self.decay_coeff = coefficientFromSeconds(decay, self.sample_rate);
        self.curve = 0.58 + clamp01(curve_amount) * 2.15;
    }

    pub fn trigger(self: *DecayEnvelope, amount: f64) void {
        const limited_amount = limit(0, 1.8, amount);
        self.gate = @max(self.gate, limited_amount);
        self.value = @max(self.value, limited_amount * 0.02);
    }

    fn process(self: *DecayEnvelope) f64 {
        self.gate *= self.gate_coeff;
        if (self.gate < 0.0000001) self.gate = 0;
        if (self.gate > self.value) {
            self.value = self.gate + self.attack_coeff * (self.value - self.gate);
        } else {
            self.value *= self.decay_coeff;
        }
        if (self.value < 0.0000001) self.value = 0;
        return pow(limit(0, 1.5, self.value), self.curve);
    }

    pub fn isActive(self: *const DecayEnvelope) bool {
        return self.value > 0.0000001 or self.gate > 0.0000001;
    }
};

const StateVariableFilter = struct {
    const Outputs = struct {
        low: f64 = 0,
        band: f64 = 0,
        high: f64 = 0,
    };
    sample_rate: f64 = 44100,
    ic1eq: f64 = 0,
    ic2eq: f64 = 0,

    pub fn prepare(self: *StateVariableFilter, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
    }

    pub fn reset(self: *StateVariableFilter) void {
        self.ic1eq = 0;
        self.ic2eq = 0;
    }

    fn processLowpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).low;
    }

    fn processBandpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).band;
    }

    fn processMixed(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64, high_mix: f64) f64 {
        const outputs = self.process(input, cutoff_hz, resonance);
        const bright = clamp01(high_mix);
        const low_mix = 0.82 - bright * 0.54;
        const band_mix = 0.16 + clamp01(resonance) * 0.24;
        const high_amount = 0.04 + bright * 0.68;
        return outputs.low * low_mix + outputs.band * band_mix + outputs.high * high_amount;
    }

    fn hasTail(self: *const StateVariableFilter) bool {
        return @abs(self.ic1eq) > 0.000001 or @abs(self.ic2eq) > 0.000001;
    }

    fn process(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) Outputs {
        const cutoff = limit(20, self.sample_rate * 0.46, cutoff_hz);
        const g = tan(pi * cutoff / self.sample_rate);
        const q = 0.52 + clamp01(resonance) * 5.8;
        const k = 1 / q;
        const a1 = 1 / (1 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;
        const v3 = input - self.ic2eq;
        const v1 = a1 * self.ic1eq + a2 * v3;
        const v2 = self.ic2eq + a2 * self.ic1eq + a3 * v3;
        self.ic1eq = limit(-16, 16, 2 * v1 - self.ic1eq);
        self.ic2eq = limit(-16, 16, 2 * v2 - self.ic2eq);
        var outputs: Outputs = .{};
        outputs.low = v2;
        outputs.band = v1;
        outputs.high = input - k * v1 - v2;
        return outputs;
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
trigger_frequency_hz: f64 = 92,
body_envelope: DecayEnvelope = .{},
momentum_envelope: DecayEnvelope = .{},
click_envelope: DecayEnvelope = .{},
noise_envelope: DecayEnvelope = .{},
singularity_filter: StateVariableFilter = .{},
post_filter: StateVariableFilter = .{},
x: f64 = 0.1,
y: f64 = 0,
z: f64 = 0,
px: f64 = 0.5,
py: f64 = 0,
pz: f64 = 0,
singularity_memory: f64 = 0,
density_memory: f64 = 0,
last_event_amount: f64 = 0,
click_phase: f64 = 0,
noise_low: f64 = 0,
noise_tilt: f64 = 0,
compander_envelope: f64 = 0,
limiter_envelope: f64 = 0,
dc_block_x: f64 = 0,
dc_block_y: f64 = 0,
random: Random = .{ .seed = 0x4e455554524f4e44 },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.body_envelope.prepare(self.sample_rate);
    self.momentum_envelope.prepare(self.sample_rate);
    self.click_envelope.prepare(self.sample_rate);
    self.noise_envelope.prepare(self.sample_rate);
    self.singularity_filter.prepare(self.sample_rate);
    self.post_filter.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.trigger_frequency_hz = self.parameters.px_momentum_hz;
    self.body_envelope.reset();
    self.momentum_envelope.reset();
    self.click_envelope.reset();
    self.noise_envelope.reset();
    self.singularity_filter.reset();
    self.post_filter.reset();
    self.x = 0.1;
    self.y = 0;
    self.z = 0;
    self.px = 0.5;
    self.py = 0;
    self.pz = 0;
    self.singularity_memory = 0;
    self.density_memory = 0;
    self.last_event_amount = 0;
    self.click_phase = 0;
    self.noise_low = 0;
    self.noise_tilt = 0;
    self.compander_envelope = 0;
    self.limiter_envelope = 0;
    self.dc_block_x = 0;
    self.dc_block_y = 0;
}

pub fn trigger(self: *Self, velocity: f64, midi_note_number: i32) void {
    self.trigger_velocity = limit(0, 1, velocity);
    self.resetPhaseSpace(self.trigger_velocity, midi_note_number);
    const model = limitInt(0, 3, self.parameters.collapse_model);
    const mass = limit(0.4, 5.2, self.parameters.stellar_mass);
    const mass_push = smoothStep((mass - 2.2) / 2.2);
    const collapse_bias = modelScale(model, 0.82, 1, 1.24, 1.48);
    self.body_envelope.trigger(self.trigger_velocity * (0.56 + self.parameters.x_constraint * 0.22 + mass_push * 0.28) * collapse_bias);
    self.momentum_envelope.trigger(self.trigger_velocity * (0.48 + self.parameters.heisenberg * 0.34 + self.parameters.py_velocity * 0.24));
    self.click_envelope.trigger(self.trigger_velocity * (0.3 + self.parameters.impact * 0.72 + self.parameters.click * 0.34));
    self.noise_envelope.trigger(self.trigger_velocity * (0.2 + self.parameters.noise_level * 0.48 + self.parameters.singularity * 0.48 + mass_push * 0.22));
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const body_amount = self.body_envelope.process();
    const momentum_amount = self.momentum_envelope.process();
    const click_amount = self.click_envelope.process();
    const noise_amount = self.noise_envelope.process();
    const source_active = body_amount > 0 or momentum_amount > 0 or click_amount > 0 or noise_amount > 0;
    if (!source_active) self.decayResidualState();
    if (!source_active and !self.hasCircuitTail()) return 0;
    var signal: f64 = 0;
    if (body_amount > 0 or momentum_amount > 0) signal += self.processPhaseSpace(body_amount, momentum_amount);
    if (click_amount > 0) signal += self.processImpact(click_amount);
    if (noise_amount > 0 or source_active and self.last_event_amount > 0.0001) signal += self.processSingularityNoise(noise_amount);
    signal = self.processOutput(signal);
    return limit(-1, 1, signal * self.parameters.output_gain);
}

pub fn isActive(self: *const Self) bool {
    return self.body_envelope.isActive() or self.momentum_envelope.isActive() or self.click_envelope.isActive() or self.noise_envelope.isActive() or @abs(self.singularity_memory) > 0.000001 or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const model = limitInt(0, 3, self.parameters.collapse_model);
    const collapse = clamp01(self.parameters.collapse);
    const damping = clamp01(self.parameters.z_damping);
    const mass = limit(0.4, 5.2, self.parameters.stellar_mass);
    const mass_push = smoothStep((mass - 2.4) / 2);
    const body_seconds = limit(0.018, 2.2, (0.035 + self.parameters.decay * self.parameters.decay * 1.72) * (1.22 - damping * 0.54) * (1 - collapse * 0.3) * modelScale(model, 1.1, 0.98, 0.78, 0.58));
    const momentum_seconds = limit(0.008, 1, 0.018 + self.parameters.decay * 0.24 + self.parameters.py_velocity * 0.1);
    const noise_seconds = limit(0.004, 1.6, (0.012 + self.parameters.noise_decay * self.parameters.noise_decay * 1.26) * (1 + self.parameters.singularity * 0.42) * (1 - mass_push * 0.22));
    const click_seconds = 0.00055 + (1 - self.parameters.click) * 0.0065 + self.parameters.impact * 0.0015;
    self.body_envelope.configure(0.00045 + (1 - self.parameters.impact) * 0.0022, body_seconds, 0.3 + damping * 0.44);
    self.momentum_envelope.configure(0.00012, momentum_seconds, 0.18 + self.parameters.heisenberg * 0.34);
    self.click_envelope.configure(0.00002, click_seconds, 0.52 + self.parameters.impact * 0.4);
    self.noise_envelope.configure(0.00015 + self.parameters.collapse * 0.0005, noise_seconds, 0.34 + self.parameters.singularity * 0.46);
}

pub fn resetPhaseSpace(self: *Self, velocity: f64, midi_note_number: i32) void {
    const note_tracking = pow(2, (fl(midi_note_number) - 60) / 12 * 0.38);
    self.trigger_frequency_hz = limit(18, self.sample_rate * 0.18, self.parameters.px_momentum_hz * note_tracking);
    const constraint = clamp01(self.parameters.x_constraint);
    const start_radius = 0.58 - constraint * 0.5;
    const jitter = 0.72 + self.random.double() * 0.56;
    const phase = self.random.double() * tau;
    const tilt = self.random.double() * tau;
    self.x = cos(phase) * start_radius * jitter;
    self.y = sin(phase) * start_radius * (0.82 + self.parameters.y_threshold * 0.28);
    self.z = sin(tilt) * start_radius * (0.54 + self.parameters.z_damping * 0.42);
    const momentum = 0.28 + velocity * 0.74 + self.parameters.py_velocity * 0.42;
    self.px = momentum * (0.85 + bipolarNoise(&self.random) * 0.1);
    self.py = momentum * (0.22 + self.parameters.py_velocity * 0.62) + bipolarNoise(&self.random) * 0.08;
    self.pz = momentum * (0.14 + self.parameters.pz_feedback * 0.58) + bipolarNoise(&self.random) * 0.08;
    self.singularity_memory = 0;
    self.density_memory = 0;
    self.last_event_amount = 0;
    self.click_phase = 0;
}

fn hasCircuitTail(self: *const Self) bool {
    return self.singularity_filter.hasTail() or self.post_filter.hasTail() or self.compander_envelope > 0.000001 or self.limiter_envelope > 0.000001 or @abs(self.dc_block_y) > 0.000001;
}

fn decayResidualState(self: *Self) void {
    _ = self.singularity_filter.processMixed(0, 420 + self.parameters.tone * 4800, self.parameters.resonance, self.parameters.tone);
    self.last_event_amount *= 0.965;
    self.singularity_memory *= 0.985;
    self.density_memory *= 0.992;
    self.noise_low *= 0.92;
    self.noise_tilt *= 0.9;
    if (self.last_event_amount < 0.000001) self.last_event_amount = 0;
    if (@abs(self.singularity_memory) < 0.000001) self.singularity_memory = 0;
    if (self.density_memory < 0.000001) self.density_memory = 0;
    if (@abs(self.noise_low) < 0.000001) self.noise_low = 0;
    if (@abs(self.noise_tilt) < 0.000001) self.noise_tilt = 0;
}

fn processPhaseSpace(self: *Self, body_amount: f64, momentum_amount: f64) f64 {
    const model = limitInt(0, 3, self.parameters.collapse_model);
    const mass = limit(0.4, 5.2, self.parameters.stellar_mass * modelScale(model, 0.86, 1, 1.12, 1.3));
    const h_bar = limit(0.01, 2, self.parameters.heisenberg);
    const collapse = clamp01(self.parameters.collapse);
    const spin = clamp01(self.parameters.spin);
    const shear = clamp01(self.parameters.py_velocity) * 0.72 + clamp01(self.parameters.pz_feedback) * 0.46;
    const damping = 0.0025 + clamp01(self.parameters.z_damping) * 0.04 + (1 - body_amount) * 0.006;
    const pitch_push = 1 + momentum_amount * (0.24 + self.parameters.py_velocity * 1.12 + collapse * 1.8) + smoothStep((mass - 2.7) / 1.3) * self.parameters.singularity * 0.34;
    const frequency_hz = limit(8, self.sample_rate * 0.22, self.trigger_frequency_hz * pitch_push);
    const step = limit(0.00002, 0.16, tau * frequency_hz * self.inverse_sample_rate);
    var r_squared: f64 = self.x * self.x + self.y * self.y + self.z * self.z;
    r_squared = @max(0.000001, r_squared);
    const radius = @sqrt(r_squared);
    const density = mass / (radius + 0.035);
    const critical_radius = 0.08 + clamp01(self.parameters.event_horizon) * 0.52;
    const event_amount = smoothStep((mass - 2.65) / 1.1) * smoothStep((critical_radius - radius) / @max(0.08, critical_radius)) * (0.34 + collapse * 0.66);
    self.density_memory = self.density_memory * 0.985 + density * 0.015;
    self.last_event_amount = self.last_event_amount * 0.88 + event_amount * 0.12;
    const uncertainty_force = h_bar / @max(0.045, radius);
    const gravity = mass * (0.42 + collapse * 1.2) + self.density_memory * 0.012;
    const phase_spin = spin * (0.14 + event_amount * 0.36);
    const feedback = clamp01(self.parameters.pz_feedback);
    self.px += (-self.x * gravity + (self.py - self.pz) * phase_spin + self.px * uncertainty_force * (0.0035 + collapse * 0.012) + self.singularity_memory * feedback * 0.05) * step;
    self.py += (-self.y * gravity * (0.78 + self.parameters.y_threshold * 0.28) + (self.pz - self.px) * phase_spin * 0.84 + self.py * uncertainty_force * (0.0025 + self.parameters.py_velocity * 0.01) + self.x * shear * 0.075) * step;
    self.pz += (-self.z * gravity * (1.08 + self.parameters.z_damping * 0.25) + (self.px - self.py) * phase_spin * 1.18 + self.pz * uncertainty_force * (0.002 + feedback * 0.012) + self.y * feedback * 0.09) * step;
    const momentum_damp = limit(0, 0.18, damping + event_amount * 0.01);
    self.px *= 1 - momentum_damp;
    self.py *= 1 - momentum_damp * 0.88;
    self.pz *= 1 - momentum_damp * 0.76;
    const outside_x = self.px + self.y * phase_spin * 0.16;
    const outside_y = self.py + self.z * phase_spin * 0.12;
    const outside_z = self.pz + self.x * phase_spin * 0.1;
    const inside_scale = 0.24 + r_squared * (0.84 + mass * 0.18);
    const inside_x = -self.px * inside_scale + self.py * shear * 0.42;
    const inside_y = -self.py * inside_scale + self.pz * shear * 0.36;
    const inside_z = -self.pz * inside_scale + self.px * shear * 0.3;
    self.x += (outside_x * (1 - event_amount) + inside_x * event_amount) * step;
    self.y += (outside_y * (1 - event_amount) + inside_y * event_amount) * step;
    self.z += (outside_z * (1 - event_amount) + inside_z * event_amount) * step;
    const space_limit = 0.44 + (1 - clamp01(self.parameters.x_constraint)) * 0.82;
    const wave_threshold = 0.12 + clamp01(self.parameters.y_threshold) * 0.78;
    self.x = tanh(self.x / space_limit) * space_limit;
    self.y = tanh(self.y / wave_threshold) * wave_threshold;
    self.z = tanh(self.z / (0.52 + self.parameters.z_damping * 0.5)) * (0.52 + self.parameters.z_damping * 0.5);
    self.px = tanh(self.px * 0.42) * 2.38;
    self.py = tanh(self.py * 0.46) * 2.18;
    self.pz = tanh(self.pz * 0.5) * 2;
    const singularity_input = (self.x + self.y * 0.72 + self.z * 0.48 + bipolarNoise(&self.random) * 0.18) * event_amount * (0.14 + self.parameters.singularity * 0.32 + collapse * 0.18);
    self.singularity_memory = self.singularity_memory * (0.986 - event_amount * 0.035) + singularity_input;
    self.singularity_memory = limit(-1.5, 1.5, self.singularity_memory);
    if (!std.math.isFinite(self.x + self.y + self.z + self.px + self.py + self.pz + self.singularity_memory)) {
        self.x = 0.1;
        self.y = 0;
        self.z = 0;
        self.px = 0.4;
        self.py = 0;
        self.pz = 0;
        self.singularity_memory = 0;
        return 0;
    }
    const position_signal = self.x * 0.68 + self.y * 0.42 + self.z * 0.24;
    const momentum_signal = self.px * 0.13 + self.py * 0.19 + self.pz * 0.1;
    const folded = softFold(position_signal + momentum_signal * (0.34 + momentum_amount * 0.74), self.parameters.fold + event_amount * 0.38);
    const event_signal = self.singularity_memory * (0.38 + self.parameters.singularity * 0.52);
    return (folded * (0.78 + self.trigger_velocity * 0.26) + event_signal) * limit(0, 1.4, body_amount + momentum_amount * 0.22);
}

fn processImpact(self: *Self, click_amount: f64) f64 {
    const frequency = 1600 + self.parameters.click * 7600 + self.parameters.impact * 4200 + self.last_event_amount * 3600;
    self.click_phase = wrapPhase(self.click_phase + tau * frequency * self.inverse_sample_rate);
    const noise = bipolarNoise(&self.random);
    const tick = sin(self.click_phase) * (0.42 + self.parameters.click * 0.48) + noise * (0.18 + self.parameters.impact * 0.26);
    const spike = click_amount * click_amount * self.parameters.impact * 0.68;
    return tick * click_amount * (0.22 + self.parameters.click * 0.42) + spike * (0.44 + self.trigger_velocity * 0.3);
}

fn processSingularityNoise(self: *Self, noise_amount: f64) f64 {
    const white = bipolarNoise(&self.random);
    const colour = clamp01(self.parameters.tone);
    const low_coeff = 0.74 + (1 - colour) * 0.22;
    const tilt_coeff = 0.3 + colour * 0.58;
    self.noise_low = self.noise_low * low_coeff + white * (1 - low_coeff);
    const high = white - self.noise_low;
    self.noise_tilt = self.noise_tilt * tilt_coeff + high * (1 - tilt_coeff);
    const coloured = high * (0.38 + colour * 0.66) + self.noise_tilt * (0.18 + colour * 0.28) + self.noise_low * (0.26 - colour * 0.16);
    const mass_push = smoothStep((self.parameters.stellar_mass - 2.45) / 1.55);
    const amount = (self.parameters.noise_level * 0.64 + self.parameters.singularity * (0.25 + mass_push * 0.75) + self.last_event_amount * 0.54) * limit(0, 1.4, noise_amount + self.last_event_amount * 0.34);
    const cutoff = 460 + self.parameters.tone * self.parameters.tone * 11800 + self.last_event_amount * 4200;
    const resonant = self.singularity_filter.processMixed(coloured, cutoff, self.parameters.resonance + self.last_event_amount * 0.18, self.parameters.tone);
    return resonant * amount;
}

fn processOutput(self: *Self, input: f64) f64 {
    const mass_push = smoothStep((self.parameters.stellar_mass - 2.6) / 1.4);
    var signal: f64 = input + self.singularity_memory * self.last_event_amount * self.parameters.pz_feedback * 0.2;
    const drive = 1 + self.parameters.drive * 5.8 + mass_push * self.parameters.collapse * 2.2;
    signal = tanh(signal * drive);
    signal = softFold(signal, self.parameters.fold + self.last_event_amount * 0.24);
    const cutoff = 240 + self.parameters.tone * self.parameters.tone * 14200 + self.parameters.click * 1400 + self.last_event_amount * 2600;
    signal = self.post_filter.processMixed(signal, cutoff, self.parameters.resonance, self.parameters.tone);
    const detector = @abs(signal);
    const attack = exp(-1 / (self.sample_rate * 0.0025));
    const release = exp(-1 / (self.sample_rate * (0.07 + self.parameters.decay * 0.05)));
    const coeff = if (detector > self.compander_envelope) attack else release;
    self.compander_envelope = coeff * self.compander_envelope + (1 - coeff) * detector;
    const squeeze = 1 / (1 + self.compander_envelope * self.parameters.compression * 6.2);
    signal *= squeeze * (1 + self.parameters.compression * 0.3);
    const limited_detector = @abs(signal);
    const limiter_attack = exp(-1 / (self.sample_rate * 0.0012));
    const limiter_release = exp(-1 / (self.sample_rate * 0.075));
    const limiter_coeff = if (limited_detector > self.limiter_envelope) limiter_attack else limiter_release;
    self.limiter_envelope = limiter_coeff * self.limiter_envelope + (1 - limiter_coeff) * limited_detector;
    const reduction = 1 / (1 + @max(0, self.limiter_envelope - 0.72) * 9);
    signal = tanh(signal * reduction * 1.04);
    return self.removeDc(signal);
}

fn removeDc(self: *Self, input: f64) f64 {
    const output = input - self.dc_block_x + 0.995 * self.dc_block_y;
    self.dc_block_x = input;
    self.dc_block_y = output;
    return output;
}

fn modelScale(model: i32, stable: f64, degenerate: f64, horizon: f64, singularity: f64) f64 {
    if (model == 0) return stable;
    if (model == 1) return degenerate;
    if (model == 2) return horizon;
    return singularity;
}

fn softFold(input: f64, amount: f64) f64 {
    const fold_amount = clamp01(amount);
    if (fold_amount <= 0.000001) return input;
    const folded = sin(input * (1 + fold_amount * 5.6));
    const clipped = tanh(input * (1 + fold_amount * 4));
    return input * (1 - fold_amount) + (folded * 0.62 + clipped * 0.38) * fold_amount;
}
