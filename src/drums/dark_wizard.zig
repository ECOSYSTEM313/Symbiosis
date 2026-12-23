//! DARK WIZARD, a snare drum after the circuits of early drum machines.
//! Ported from github.com/deastrobooking/DARK_WIZARD.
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
    circuit_model: i32 = 1,
    tune_hz: f64 = 188,
    pitch_drop_hz: f64 = 42,
    body_level: f64 = 0.54,
    shell_level: f64 = 0.36,
    tension: f64 = 0.66,
    damping: f64 = 0.42,
    impact_level: f64 = 0.46,
    click_level: f64 = 0.38,
    snap_level: f64 = 0.7,
    decay: f64 = 0.34,
    wire_level: f64 = 0.78,
    wire_decay: f64 = 0.23,
    wire_tone: f64 = 0.64,
    rattle: f64 = 0.42,
    noise_level: f64 = 0.62,
    noise_decay: f64 = 0.19,
    noise_color: f64 = 0.58,
    choke: f64 = 0.16,
    tone: f64 = 0.68,
    resonance: f64 = 0.22,
    drive: f64 = 0.48,
    saturation: f64 = 0.28,
    compression: f64 = 0.38,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "circuit_model", .name = "MODEL", .labels = &.{ "606 Dry", "808 Bloom", "909 Snap", "CR Dust" }, .initial = 1 },
    .{ .field = "tune_hz", .name = "TUNE", .min = 110, .max = 320, .initial = 188, .per = 1, .log = true },
    .{ .field = "pitch_drop_hz", .name = "DROP", .min = 0, .max = 170, .initial = 42, .per = 1 },
    share("body_level", "BODY", 54),
    share("shell_level", "SHELL", 36),
    share("tension", "TENSION", 66),
    share("damping", "DAMP", 42),
    share("impact_level", "IMPACT", 46),
    share("click_level", "CLICK", 38),
    share("snap_level", "SNAP", 70),
    .{ .field = "decay", .name = "BODY DEC", .min = 20, .max = 1400, .initial = 340, .per = 1000, .log = true },
    share("wire_level", "WIRE", 78),
    .{ .field = "wire_decay", .name = "WIRE DEC", .min = 12, .max = 1200, .initial = 230, .per = 1000, .log = true },
    share("wire_tone", "WIRE TN", 64),
    share("rattle", "RATTLE", 42),
    share("noise_level", "NOISE", 62),
    .{ .field = "noise_decay", .name = "NOISE DC", .min = 6, .max = 1000, .initial = 190, .per = 1000, .log = true },
    share("noise_color", "COLOR", 58),
    share("choke", "CHOKE", 16),
    share("tone", "TONE", 68),
    share("resonance", "RESO", 22),
    share("drive", "DRIVE", 48),
    share("saturation", "DIODE", 28),
    share("compression", "COMPAND", 38),
    share("output_gain", "OUTPUT", 82),
};

const RcEnvelope = struct {
    sample_rate: f64 = 44100,
    value: f64 = 0,
    gate: f64 = 0,
    gate_coeff: f64 = 0,
    attack_coeff: f64 = 0,
    decay_coeff: f64 = 0,
    curve: f64 = 1,

    pub fn prepare(self: *RcEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.configure(0.0008, 0.2, 0);
        self.reset();
    }

    pub fn reset(self: *RcEnvelope) void {
        self.value = 0;
        self.gate = 0;
    }

    fn configure(self: *RcEnvelope, attack_seconds: f64, decay_seconds: f64, curve_amount: f64) void {
        const attack = limit(0.00002, 0.05, attack_seconds);
        const decay = limit(0.002, 4, decay_seconds);
        self.gate_coeff = coefficientFromSeconds(0.00045 + attack * 0.5, self.sample_rate);
        self.attack_coeff = coefficientFromSeconds(attack, self.sample_rate);
        self.decay_coeff = coefficientFromSeconds(decay, self.sample_rate);
        self.curve = 0.62 + clamp01(curve_amount) * 1.95;
    }

    pub fn trigger(self: *RcEnvelope, amount: f64) void {
        const limited_amount = limit(0, 1.5, amount);
        self.gate = @max(self.gate, limited_amount);
        self.value = @max(self.value, limited_amount * 0.015);
    }

    fn process(self: *RcEnvelope) f64 {
        self.gate *= self.gate_coeff;
        if (self.gate < 0.0000001) self.gate = 0;
        if (self.gate > self.value) {
            self.value = self.gate + self.attack_coeff * (self.value - self.gate);
        } else {
            self.value *= self.decay_coeff;
        }
        if (self.value < 0.0000001) self.value = 0;
        return pow(limit(0, 1.4, self.value), self.curve);
    }

    pub fn isActive(self: *const RcEnvelope) bool {
        return self.value > 0.0000001 or self.gate > 0.0000001;
    }
};

const ToneFilter = struct {
    sample_rate: f64 = 44100,
    ic1eq: f64 = 0,
    ic2eq: f64 = 0,
    last_output: f64 = 0,

    pub fn prepare(self: *ToneFilter, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
    }

    pub fn reset(self: *ToneFilter) void {
        self.ic1eq = 0;
        self.ic2eq = 0;
        self.last_output = 0;
    }

    fn process(self: *ToneFilter, input: f64, cutoff_hz: f64, resonance: f64, tone: f64, feedback: f64) f64 {
        const cutoff = limit(40, self.sample_rate * 0.44, cutoff_hz);
        const g = tan(pi * cutoff / self.sample_rate);
        const q = 0.58 + clamp01(resonance) * 4.8;
        const k = 1 / q;
        const driven_input = tanh(input + self.last_output * clamp01(feedback) * 0.34);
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
        const band = v1;
        const high = driven_input - k * band - low;
        const bright = clamp01(tone);
        const low_mix = 0.72 - bright * 0.32;
        const band_mix = 0.18 + clamp01(resonance) * 0.18;
        const high_mix = 0.07 + bright * 0.34;
        self.last_output = tanh(low * low_mix + band * band_mix + high * high_mix);
        return self.last_output;
    }

    fn hasTail(self: *const ToneFilter) bool {
        return @abs(self.ic1eq) > 0.000001 or @abs(self.ic2eq) > 0.000001 or @abs(self.last_output) > 0.000001;
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
body_envelope: RcEnvelope = .{},
wire_envelope: RcEnvelope = .{},
noise_envelope: RcEnvelope = .{},
click_envelope: RcEnvelope = .{},
tone_filter: ToneFilter = .{},
pitch_envelope: f64 = 0,
pitch_coeff: f64 = 0,
body_phase_a: f64 = 0,
body_phase_b: f64 = 0,
shell_phase: f64 = 0,
click_phase: f64 = 0,
noise_low: f64 = 0,
noise_tilt: f64 = 0,
wire_low1: f64 = 0,
wire_band1: f64 = 0,
wire_low2: f64 = 0,
wire_band2: f64 = 0,
wire_low3: f64 = 0,
wire_band3: f64 = 0,
preamp_memory: f64 = 0,
compander_envelope: f64 = 0,
limiter_envelope: f64 = 0,
dc_block_x: f64 = 0,
dc_block_y: f64 = 0,
random: Random = .{ .seed = 0x444b575a534e4152 },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.body_envelope.prepare(self.sample_rate);
    self.wire_envelope.prepare(self.sample_rate);
    self.noise_envelope.prepare(self.sample_rate);
    self.click_envelope.prepare(self.sample_rate);
    self.tone_filter.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.body_envelope.reset();
    self.wire_envelope.reset();
    self.noise_envelope.reset();
    self.click_envelope.reset();
    self.tone_filter.reset();
    self.pitch_envelope = 0;
    self.body_phase_a = 0;
    self.body_phase_b = 0;
    self.shell_phase = 0;
    self.click_phase = 0;
    self.noise_low = 0;
    self.noise_tilt = 0;
    self.wire_low1 = 0;
    self.wire_band1 = 0;
    self.wire_low2 = 0;
    self.wire_band2 = 0;
    self.wire_low3 = 0;
    self.wire_band3 = 0;
    self.preamp_memory = 0;
    self.compander_envelope = 0;
    self.limiter_envelope = 0;
    self.dc_block_x = 0;
    self.dc_block_y = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    const model = limitInt(0, 3, self.parameters.circuit_model);
    const hard = clamp01(self.parameters.impact_level);
    const wire_bias = modelScale(model, 1.06, 0.92, 1.18, 0.82);
    const body_bias = modelScale(model, 0.78, 1.24, 0.92, 0.7);
    const click_bias = modelScale(model, 1.22, 0.75, 1.32, 0.96);
    self.body_envelope.trigger(self.trigger_velocity * (0.42 + hard * 0.28 + body_bias * 0.34));
    self.wire_envelope.trigger(self.trigger_velocity * (0.52 + self.parameters.snap_level * 0.38) * wire_bias);
    self.noise_envelope.trigger(self.trigger_velocity * (0.48 + self.parameters.noise_level * 0.52));
    self.click_envelope.trigger(self.trigger_velocity * (0.48 + hard * 0.74) * click_bias);
    self.pitch_envelope = @max(self.pitch_envelope, self.trigger_velocity * (0.55 + hard * 0.45));
    self.body_phase_a = 0;
    self.body_phase_b = 0;
    self.shell_phase = 0;
    self.click_phase = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const body_amount = self.body_envelope.process();
    const wire_amount = self.wire_envelope.process();
    const noise_amount = self.noise_envelope.process();
    const click_amount = self.click_envelope.process();
    self.pitch_envelope *= self.pitch_coeff;
    if (self.pitch_envelope < 0.0000001) self.pitch_envelope = 0;
    const source_active = body_amount > 0 or wire_amount > 0 or noise_amount > 0 or click_amount > 0 or self.pitch_envelope > 0;
    if (!source_active and !self.hasCircuitTail()) return 0;
    const body: f64 = if (source_active) self.generateBody(body_amount, self.pitch_envelope) else 0;
    const impact: f64 = if (source_active) self.generateImpact(click_amount) else 0;
    const wires: f64 = if (source_active) self.generateWires(wire_amount, noise_amount) else 0;
    var signal: f64 = body + impact + wires;
    signal = self.transistorPreamp(signal);
    signal = self.diodeClip(signal);
    const model = limitInt(0, 3, self.parameters.circuit_model);
    const tone_lift = pow(clamp01(self.parameters.tone), 1.8);
    const cutoff = 1050 + tone_lift * 10500 + click_amount * (2200 + self.parameters.snap_level * 3600) + modelScale(model, -320, 420, 1100, -760);
    const feedback = 0.08 + self.parameters.saturation * 0.18 + self.parameters.rattle * 0.12;
    signal = self.tone_filter.process(signal, cutoff, self.parameters.resonance, self.parameters.tone, feedback);
    signal = self.analogCompander(signal);
    signal = self.outputLimiter(signal);
    signal = self.removeDc(signal);
    return limit(-1, 1, signal * self.parameters.output_gain);
}

pub fn isActive(self: *const Self) bool {
    return self.body_envelope.isActive() or self.wire_envelope.isActive() or self.noise_envelope.isActive() or self.click_envelope.isActive() or self.pitch_envelope > 0.000001 or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const model = limitInt(0, 3, self.parameters.circuit_model);
    const tension = clamp01(self.parameters.tension);
    const damping = clamp01(self.parameters.damping);
    const choke = clamp01(self.parameters.choke);
    const body_seconds = limit(0.028, 1.6, 0.055 + self.parameters.decay * 1.05 * (1.18 - damping * 0.62) * (1 - choke * 0.58) * modelScale(model, 0.62, 1.26, 0.82, 0.52));
    const wire_seconds = limit(0.012, 1.5, 0.02 + self.parameters.wire_decay * 0.92 * (1 - choke * 0.54) * modelScale(model, 0.68, 1.15, 0.84, 0.5));
    const noise_seconds = limit(0.006, 1.25, 0.012 + self.parameters.noise_decay * 0.82 * (1 - choke * 0.6) * modelScale(model, 0.62, 1.1, 0.82, 0.48));
    const click_seconds = 0.0011 + (1 - self.parameters.impact_level) * 0.006 + self.parameters.click_level * 0.003;
    self.body_envelope.configure(0.0009 + (1 - tension) * 0.0018, body_seconds, 0.36 + damping * 0.34);
    self.wire_envelope.configure(0.00025 + (1 - self.parameters.snap_level) * 0.0016, wire_seconds, 0.18 + self.parameters.rattle * 0.44);
    self.noise_envelope.configure(0.00018, noise_seconds, 0.28 + self.parameters.noise_color * 0.24);
    self.click_envelope.configure(0.00002, click_seconds, 0.46 + self.parameters.impact_level * 0.34);
    self.pitch_coeff = coefficientFromSeconds(0.01 + (1 - tension) * 0.045 + damping * 0.022 + modelScale(model, -0.001, 0.018, 0.006, -0.002), self.sample_rate);
}

fn hasCircuitTail(self: *const Self) bool {
    return self.tone_filter.hasTail() or @abs(self.preamp_memory) > 0.000001 or self.compander_envelope > 0.000001 or self.limiter_envelope > 0.000001 or @abs(self.dc_block_y) > 0.000001;
}

fn generateBody(self: *Self, body_amount: f64, pitch_amount: f64) f64 {
    if (body_amount <= 0) return 0;
    const model = limitInt(0, 3, self.parameters.circuit_model);
    const tension = clamp01(self.parameters.tension);
    const damping = clamp01(self.parameters.damping);
    const base = limit(82, self.sample_rate * 0.16, self.parameters.tune_hz * modelScale(model, 1.06, 0.86, 1.12, 0.94) * (0.88 + tension * 0.28));
    const drop = self.parameters.pitch_drop_hz * pow(clamp01(pitch_amount), 1.28) * modelScale(model, 0.72, 1.22, 1.08, 0.46);
    const frequency_a = limit(40, self.sample_rate * 0.18, base + drop);
    const frequency_b = frequency_a * (1.46 + self.parameters.shell_level * 0.22 + modelScale(model, -0.03, 0.02, 0.08, -0.1));
    const shell_frequency = frequency_a * (2.02 + self.parameters.tension * 0.42);
    self.body_phase_a = wrapPhase(self.body_phase_a + tau * frequency_a * self.inverse_sample_rate);
    self.body_phase_b = wrapPhase(self.body_phase_b + tau * frequency_b * self.inverse_sample_rate);
    self.shell_phase = wrapPhase(self.shell_phase + tau * shell_frequency * self.inverse_sample_rate);
    const head = sin(self.body_phase_a);
    const bridged_t = head + sin(self.body_phase_a * 2 + 0.12) * (0.05 + tension * 0.08);
    const lower_head = sin(self.body_phase_b) * (0.2 + self.parameters.shell_level * 0.35);
    const shell = sin(self.shell_phase) * (0.08 + self.parameters.shell_level * 0.22) * (1 - damping * 0.45);
    var body: f64 = bridged_t * (0.48 + self.parameters.body_level * 0.4) + lower_head + shell;
    if (model == 0) {
        body = tanh(body * 1.18) * 0.86;
    } else if (model == 1) {
        body += sin(self.body_phase_a * 0.5) * self.parameters.body_level * 0.1;
    } else if (model == 2) {
        body = tanh(body * (1 + self.parameters.drive * 0.82));
    } else {
        body += (self.random.float() * 2 - 1) * body_amount * self.parameters.rattle * 0.018;
    }
    return body * body_amount * (0.42 + self.trigger_velocity * 0.58);
}

fn generateImpact(self: *Self, click_amount: f64) f64 {
    if (click_amount <= 0) return 0;
    const model = limitInt(0, 3, self.parameters.circuit_model);
    const click_frequency = 1250 + self.parameters.impact_level * 5200 + self.parameters.snap_level * 2400 + modelScale(model, 1200, -420, 2100, 280);
    self.click_phase = wrapPhase(self.click_phase + tau * click_frequency * self.inverse_sample_rate);
    const noise = self.random.float() * 2 - 1;
    const tick = sin(self.click_phase) * (0.54 + self.parameters.click_level * 0.42) + noise * (0.18 + self.parameters.snap_level * 0.18);
    const spike = click_amount * click_amount * self.parameters.impact_level * 0.5;
    return tick * click_amount * self.parameters.click_level * 0.46 + spike * modelScale(model, 1.1, 0.72, 1.18, 0.82);
}

fn generateWires(self: *Self, wire_amount: f64, noise_amount: f64) f64 {
    if (wire_amount <= 0 and noise_amount <= 0) return 0;
    const model = limitInt(0, 3, self.parameters.circuit_model);
    const white = self.random.float() * 2 - 1;
    const colour = clamp01(self.parameters.noise_color);
    const low_coeff = 0.82 + (1 - colour) * 0.14;
    const tilt_coeff = 0.36 + colour * 0.48;
    self.noise_low = self.noise_low * low_coeff + white * (1 - low_coeff);
    const high = white - self.noise_low;
    self.noise_tilt = self.noise_tilt * tilt_coeff + high * (1 - tilt_coeff);
    const filtered_noise = high * (0.42 + colour * 0.54) + self.noise_tilt * (0.2 + colour * 0.26) + self.noise_low * (0.22 - colour * 0.16);
    const wire_base = 2450 + self.parameters.wire_tone * 4550 + modelScale(model, 420, -760, 1200, -940);
    const q = 1.3 + self.parameters.rattle * 5.6 + self.parameters.resonance * 1.8;
    const wire1 = self.processWireResonator(filtered_noise, wire_base, q, &self.wire_low1, &self.wire_band1);
    const wire2 = self.processWireResonator(filtered_noise, wire_base * (1.42 + self.parameters.rattle * 0.2), q * 0.82, &self.wire_low2, &self.wire_band2);
    const wire3 = self.processWireResonator(filtered_noise, wire_base * (2.12 - self.parameters.wire_tone * 0.28), q * 0.64, &self.wire_low3, &self.wire_band3);
    const rattle_mix = wire1 * 0.56 + wire2 * 0.32 + wire3 * 0.2;
    const raw_noise = filtered_noise * self.parameters.noise_level * noise_amount * 0.26;
    const wires = rattle_mix * wire_amount * self.parameters.wire_level * (0.52 + self.parameters.snap_level * 0.52);
    return (raw_noise + wires) * modelScale(model, 0.86, 1.03, 1.1, 0.72);
}

fn processWireResonator(self: *Self, input: f64, frequency_hz: f64, q: f64, low_state: *f64, band_state: *f64) f64 {
    const frequency = limit(80, self.sample_rate * 0.42, frequency_hz);
    const f = limit(0.0001, 1.85, 2 * sin(pi * frequency * self.inverse_sample_rate));
    const damp = 1 / limit(0.35, 12, q);
    const high = input - low_state.* - band_state.* * damp;
    band_state.* += f * high;
    low_state.* += f * band_state.*;
    low_state.* = limit(-6, 6, low_state.*);
    band_state.* = limit(-6, 6, band_state.*);
    return band_state.*;
}

fn transistorPreamp(self: *Self, input: f64) f64 {
    self.preamp_memory = self.preamp_memory * 0.972 + input * 0.028;
    const drive = 1 + self.parameters.drive * 5.6;
    var signal: f64 = input + self.preamp_memory * (0.1 + self.parameters.drive * 0.28);
    signal = tanh(signal * drive);
    const asymmetry = signal * signal * (0.02 + self.parameters.drive * 0.075);
    return signal + asymmetry;
}

fn diodeClip(self: *const Self, input: f64) f64 {
    const amount = clamp01(self.parameters.saturation);
    if (amount <= 0.000001) return input;
    const hard = tanh(input * (1 + amount * 7.5));
    const diode = hard - hard * hard * hard * (0.055 + amount * 0.08);
    return input * (1 - amount * 0.56) + diode * amount * 0.72;
}

fn analogCompander(self: *Self, input: f64) f64 {
    const detector = @abs(input);
    const attack = coefficientFromSeconds(0.0035, self.sample_rate);
    const release = coefficientFromSeconds(0.105 + self.parameters.wire_decay * 0.1, self.sample_rate);
    const coeff = if (detector > self.compander_envelope) attack else release;
    self.compander_envelope = coeff * self.compander_envelope + (1 - coeff) * detector;
    const squeeze = 1 / (1 + self.compander_envelope * self.parameters.compression * 5.8);
    const lift = 1 + self.parameters.compression * 0.34;
    return input * squeeze * lift;
}

fn outputLimiter(self: *Self, input: f64) f64 {
    const detector = @abs(input);
    const attack = coefficientFromSeconds(0.0015, self.sample_rate);
    const release = coefficientFromSeconds(0.075, self.sample_rate);
    const coeff = if (detector > self.limiter_envelope) attack else release;
    self.limiter_envelope = coeff * self.limiter_envelope + (1 - coeff) * detector;
    const reduction = 1 / (1 + @max(0, self.limiter_envelope - 0.72) * 8);
    return tanh(input * reduction * 1.06);
}

fn removeDc(self: *Self, input: f64) f64 {
    const output = input - self.dc_block_x + 0.995 * self.dc_block_y;
    self.dc_block_x = input;
    self.dc_block_y = output;
    return output;
}

fn modelScale(model: i32, dry606: f64, bloom808: f64, snap909: f64, dusty_cr: f64) f64 {
    if (model == 0) return dry606;
    if (model == 1) return bloom808;
    if (model == 2) return snap909;
    return dusty_cr;
}
