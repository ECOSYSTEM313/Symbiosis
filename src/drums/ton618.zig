//! TON 618, an impact that falls into a black hole.
//! Ported from github.com/deastrobooking/TON_618.
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const maxInt = math.maxInt;
const int = math.int;
const pow = math.pow;
const tanh = math.tanh;
const bipolarNoise = math.bipolarNoise;
const clamp01 = math.clamp01;
const coefficientFromSeconds = math.coefficientFromSeconds;
const layerGain = math.layerGain;
const map01 = math.map01;
const exp = math.exp;
const sin = math.sin;
const tan = math.tan;
const Self = @This();

pub const Parameters = struct {
    energy: f64 = 0.68,
    beam_width: f64 = 0.44,
    afterglow: f64 = 0.42,
    redshift: f64 = 0.72,
    magnetar_spin: f64 = 0.22,
    transient_level: f64 = 0.72,
    transient_decay: f64 = 0.008,
    transient_tone_hz: f64 = 5200,
    transient_hardness: f64 = 0.72,
    noise_level: f64 = 0.58,
    noise_decay: f64 = 0.18,
    noise_color: f64 = 0.62,
    noise_resonance: f64 = 0.55,
    body_level: f64 = 0.86,
    body_start_hz: f64 = 2400,
    body_end_hz: f64 = 42,
    body_decay: f64 = 1.2,
    body_curve: f64 = 0.72,
    fm_amount: f64 = 0.28,
    fm_ratio: f64 = 2.01,
    drive: f64 = 0.55,
    fold: f64 = 0.35,
    clip: f64 = 0.22,
    crush: f64 = 0.12,
    sample_rate_reduction: f64 = 0.08,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    share("energy", "ENERGY", 68),
    share("beam_width", "BEAM", 44),
    share("afterglow", "GLOW", 42),
    share("redshift", "REDSHIFT", 72),
    share("magnetar_spin", "SPIN", 22),
    share("transient_level", "JET", 72),
    .{ .field = "transient_decay", .name = "JET DEC", .min = 10, .max = 300, .initial = 80, .per = 10000, .digits = 1, .log = true },
    .{ .field = "transient_tone_hz", .name = "JET TONE", .min = 500, .max = 12000, .initial = 5200, .per = 1, .log = true },
    share("transient_hardness", "JET HARD", 72),
    share("noise_level", "PROMPT", 58),
    .{ .field = "noise_decay", .name = "PROMPT D", .min = 5, .max = 2000, .initial = 180, .per = 1000, .log = true },
    share("noise_color", "COLOR", 62),
    share("noise_resonance", "RESO", 55),
    share("body_level", "BODY", 86),
    .{ .field = "body_start_hz", .name = "START HZ", .min = 80, .max = 12000, .initial = 2400, .per = 1, .log = true },
    .{ .field = "body_end_hz", .name = "END HZ", .min = 20, .max = 400, .initial = 42, .per = 1, .log = true },
    .{ .field = "body_decay", .name = "BODY DEC", .min = 50, .max = 10000, .initial = 1200, .per = 1000, .log = true },
    share("body_curve", "CURVE", 72),
    share("fm_amount", "FM", 28),
    .{ .field = "fm_ratio", .name = "RATIO", .min = 25, .max = 1600, .initial = 201, .digits = 2, .log = true },
    share("drive", "DRIVE", 55),
    share("fold", "FOLD", 35),
    share("clip", "CLIP", 22),
    share("crush", "CRUSH", 12),
    share("sample_rate_reduction", "COLLAPSE", 8),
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
        self.configure(0.0001, 0.2, 0);
        self.reset();
    }

    pub fn reset(self: *DecayEnvelope) void {
        self.value = 0;
        self.gate = 0;
    }

    fn configure(self: *DecayEnvelope, attack_seconds: f64, decay_seconds: f64, curve_amount: f64) void {
        const attack = limit(0.000005, 0.05, attack_seconds);
        const decay = limit(0.0002, 16, decay_seconds);
        self.gate_coeff = coefficientFromSeconds(attack * 0.55 + 0.00004, self.sample_rate);
        self.attack_coeff = coefficientFromSeconds(attack, self.sample_rate);
        self.decay_coeff = coefficientFromSeconds(decay, self.sample_rate);
        self.curve = 0.34 + clamp01(curve_amount) * 2.35;
    }

    pub fn trigger(self: *DecayEnvelope, amount: f64) void {
        const limited_amount = limit(0, 1.5, amount);
        self.gate = @max(self.gate, limited_amount);
        self.value = @max(self.value, limited_amount * 0.025);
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
        const out = self.process(input, cutoff_hz, resonance);
        return out.low + out.band * limit(0, 1, resonance) * 0.22;
    }

    fn processBandpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).band;
    }

    fn processMixed(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64, high_mix: f64) f64 {
        const out = self.process(input, cutoff_hz, resonance);
        const high = clamp01(high_mix);
        return out.low * (0.92 - high * 0.38) + out.band * (0.08 + resonance * 0.24) + out.high * high * 0.35;
    }

    fn hasTail(self: *const StateVariableFilter) bool {
        return @abs(self.ic1eq) > 0.000001 or @abs(self.ic2eq) > 0.000001;
    }

    fn process(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) Outputs {
        const cutoff = limit(12, self.sample_rate * 0.46, cutoff_hz);
        const q = limit(0.42, 18, 0.52 + resonance * 12);
        const k = 1 / q;
        const g = tan(pi * cutoff / self.sample_rate);
        const a1 = 1 / (1 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;
        const v3 = input - self.ic2eq;
        const v1 = a1 * self.ic1eq + a2 * v3;
        const v2 = self.ic2eq + a2 * self.ic1eq + a3 * v3;
        self.ic1eq = limit(-12, 12, 2 * v1 - self.ic1eq);
        self.ic2eq = limit(-12, 12, 2 * v2 - self.ic2eq);
        var output: Outputs = .{};
        output.low = v2;
        output.band = v1;
        output.high = input - k * v1 - v2;
        return output;
    }
};

const ChaosModulator = struct {
    sample_rate: f64 = 44100,
    x: f64 = 0.5,
    target: f64 = 0,
    value: f64 = 0,
    samples_until_step: i32 = 1,

    pub fn prepare(self: *ChaosModulator, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset(0.618);
    }

    pub fn reset(self: *ChaosModulator, seed: f64) void {
        self.x = limit(0.01, 0.99, seed);
        self.target = self.x * 2 - 1;
        self.value = self.target * 0.15;
        self.samples_until_step = 1;
    }

    fn process(self: *ChaosModulator, amount: f64) f64 {
        const chaos_amount = clamp01(amount);
        self.samples_until_step -= 1;
        if (self.samples_until_step <= 0) {
            const r = map01(chaos_amount, 3.18, 3.985);
            self.x = r * self.x * (1 - self.x);
            self.target = self.x * 2 - 1;
            const step_rate = map01(chaos_amount, 5, 460);
            self.samples_until_step = maxInt(1, int(self.sample_rate / step_rate));
        }
        const slew = map01(chaos_amount, 0.006, 0.18);
        self.value += (self.target - self.value) * slew;
        return limit(-1, 1, self.value);
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
transient_envelope: DecayEnvelope = .{},
noise_envelope: DecayEnvelope = .{},
body_envelope: DecayEnvelope = .{},
pitch_envelope: DecayEnvelope = .{},
fm_envelope: DecayEnvelope = .{},
noise_filter: StateVariableFilter = .{},
post_filter: StateVariableFilter = .{},
void_gate_filter: StateVariableFilter = .{},
chaos: ChaosModulator = .{},
transient_phase: f64 = 0,
body_phase: f64 = 0,
fm_phase: f64 = 0,
metallic_phase_a: f64 = 0,
metallic_phase_b: f64 = 0,
noise_low: f64 = 0,
noise_tilt: f64 = 0,
limiter_envelope: f64 = 0,
dc_block_x: f64 = 0,
dc_block_y: f64 = 0,
downsample_hold: f64 = 0,
downsample_counter: i32 = 0,
random: Random = .{ .seed = 0x544f4e363138 },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.transient_envelope.prepare(self.sample_rate);
    self.noise_envelope.prepare(self.sample_rate);
    self.body_envelope.prepare(self.sample_rate);
    self.pitch_envelope.prepare(self.sample_rate);
    self.fm_envelope.prepare(self.sample_rate);
    self.noise_filter.prepare(self.sample_rate);
    self.post_filter.prepare(self.sample_rate);
    self.void_gate_filter.prepare(self.sample_rate);
    self.chaos.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.transient_envelope.reset();
    self.noise_envelope.reset();
    self.body_envelope.reset();
    self.pitch_envelope.reset();
    self.fm_envelope.reset();
    self.noise_filter.reset();
    self.post_filter.reset();
    self.void_gate_filter.reset();
    self.chaos.reset(0.618);
    self.transient_phase = 0;
    self.body_phase = 0;
    self.fm_phase = 0;
    self.metallic_phase_a = 0;
    self.metallic_phase_b = 0;
    self.noise_low = 0;
    self.noise_tilt = 0;
    self.limiter_envelope = 0;
    self.dc_block_x = 0;
    self.dc_block_y = 0;
    self.downsample_hold = 0;
    self.downsample_counter = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    const energy = clamp01(self.parameters.energy);
    const hit = self.trigger_velocity * (0.55 + energy * 0.68);
    self.transient_envelope.trigger(hit * (0.75 + self.parameters.transient_level * 0.45));
    self.noise_envelope.trigger(hit * (0.42 + self.parameters.noise_level * 0.7));
    self.body_envelope.trigger(hit * (0.38 + self.parameters.body_level * 0.78));
    self.pitch_envelope.trigger(0.92 + energy * 0.3);
    self.fm_envelope.trigger(hit * (0.25 + self.parameters.fm_amount * 0.9));
    self.chaos.reset(0.08 + self.random.double() * 0.84);
    self.transient_phase = 0;
    self.body_phase = 0;
    self.fm_phase = 0;
    self.metallic_phase_a = self.random.double() * tau;
    self.metallic_phase_b = self.random.double() * tau;
    self.downsample_counter = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const source_was_active = self.transient_envelope.isActive() or self.noise_envelope.isActive() or self.body_envelope.isActive() or self.pitch_envelope.isActive() or self.fm_envelope.isActive();
    if (!source_was_active and !self.hasCircuitTail()) return 0;
    const chaos_value = self.chaos.process(self.parameters.magnetar_spin);
    var signal: f64 = 0;
    if (source_was_active) {
        const transient = self.processTransient(chaos_value) * layerGain(self.parameters.transient_level);
        const noise = self.processNoise(chaos_value) * layerGain(self.parameters.noise_level);
        const body = self.processBody(chaos_value) * layerGain(self.parameters.body_level);
        signal = transient + noise + body;
        const magnetar_depth = clamp01(self.parameters.magnetar_spin);
        signal *= 1 + chaos_value * magnetar_depth * 0.26;
        signal *= map01(self.parameters.energy, 0.26, 2.18);
    }
    signal = self.processAnnihilation(signal, chaos_value);
    const focus = clamp01(self.parameters.beam_width);
    const high_mix = 0.12 + (1 - focus) * 0.38;
    const post_cutoff = 72 + map01(1 - self.parameters.redshift, 0, 1600) + map01(self.parameters.energy, 900, 14800);
    signal = self.post_filter.processMixed(signal, post_cutoff * (1 + chaos_value * self.parameters.magnetar_spin * 0.08), focus * 0.86, high_mix);
    const void_cutoff = if (source_was_active) map01(self.parameters.energy, 4200, 18500) else map01(self.parameters.afterglow, 420, 82);
    signal = self.void_gate_filter.processMixed(signal, void_cutoff, if (source_was_active) 0.1 else 0.18, if (source_was_active) 0.44 else 0.02);
    signal = self.processLimiter(signal);
    signal = self.removeDc(signal);
    const gain = pow(clamp01(self.parameters.output_gain), 1.55) * 1.22;
    return limit(-1, 1, signal * gain);
}

pub fn isActive(self: *const Self) bool {
    return self.transient_envelope.isActive() or self.noise_envelope.isActive() or self.body_envelope.isActive() or self.pitch_envelope.isActive() or self.fm_envelope.isActive() or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const afterglow_scale = map01(self.parameters.afterglow, 0.42, 3.9);
    self.transient_envelope.configure(0.00001, limit(0.0005, 0.05, self.parameters.transient_decay), 0.2 + self.parameters.transient_hardness * 0.42);
    self.noise_envelope.configure(0.00008, limit(0.003, 4, self.parameters.noise_decay * (0.36 + afterglow_scale * 0.54)), 0.28 + self.parameters.noise_color * 0.26);
    self.body_envelope.configure(0.00045 + (1 - self.parameters.energy) * 0.0013, limit(0.025, 15, self.parameters.body_decay * afterglow_scale), 0.08 + self.parameters.body_curve * 0.82);
    self.pitch_envelope.configure(0.00002, limit(0.018, 12, self.parameters.body_decay * map01(self.parameters.afterglow, 0.22, 1.95)), 0.1 + self.parameters.body_curve * 0.9);
    self.fm_envelope.configure(0.00004, limit(0.01, 6, self.parameters.body_decay * map01(self.parameters.fm_amount, 0.12, 0.72) * map01(self.parameters.afterglow, 0.42, 1.4)), 0.24 + self.parameters.fm_amount * 0.48);
}

fn hasCircuitTail(self: *const Self) bool {
    return self.noise_filter.hasTail() or self.post_filter.hasTail() or self.void_gate_filter.hasTail() or self.limiter_envelope > 0.000001 or @abs(self.dc_block_y) > 0.000001;
}

fn processTransient(self: *Self, chaos_value: f64) f64 {
    const env = self.transient_envelope.process();
    if (env <= 0) return 0;
    const hardness = clamp01(self.parameters.transient_hardness);
    const frequency = limit(120, self.sample_rate * 0.42, self.parameters.transient_tone_hz * (1 + chaos_value * self.parameters.magnetar_spin * 0.045));
    self.transient_phase = wrapPhase(self.transient_phase + tau * frequency * self.inverse_sample_rate);
    const sine = sin(self.transient_phase);
    const edge: f64 = if (sine >= 0) 1 else -1;
    const spark = bipolarNoise(&self.random) * (0.12 + hardness * 0.34);
    const spike = sine * (1 - hardness * 0.42) + edge * hardness * 0.34 + spark;
    return tanh(spike * map01(hardness, 1.4, 18)) * env;
}

fn processNoise(self: *Self, chaos_value: f64) f64 {
    const env = self.noise_envelope.process();
    if (env <= 0) return 0;
    const white = bipolarNoise(&self.random);
    const color = clamp01(self.parameters.noise_color);
    self.noise_low += (0.008 + color * 0.04) * (white - self.noise_low);
    self.noise_tilt += (0.0015 + (1 - color) * 0.018) * (self.noise_low - self.noise_tilt);
    self.metallic_phase_a = wrapPhase(self.metallic_phase_a + tau * (1120 + color * 7100) * self.inverse_sample_rate);
    self.metallic_phase_b = wrapPhase(self.metallic_phase_b + tau * (1770 + self.parameters.beam_width * 9300) * self.inverse_sample_rate);
    const xor_metal: f64 = if (@as(i32, @intFromBool(sin(self.metallic_phase_a) > 0)) != @as(i32, @intFromBool(sin(self.metallic_phase_b) > 0))) 1 else -1;
    const bright_noise = white * (0.34 + color * 0.74) + self.noise_low * (0.96 - color * 0.52) + self.noise_tilt * (0.42 - color * 0.3);
    const raw_noise = bright_noise + xor_metal * (0.05 + self.parameters.noise_resonance * 0.18);
    const start_cutoff = map01(self.parameters.noise_color, 1200, 20500) * map01(self.parameters.energy, 0.74, 1.18);
    const end_cutoff = map01(self.parameters.redshift, 680, 58);
    const cutoff = end_cutoff + (start_cutoff - end_cutoff) * pow(env, 0.55);
    const resonance = limit(0, 1, self.parameters.noise_resonance * 0.68 + self.parameters.beam_width * 0.32 + chaos_value * self.parameters.magnetar_spin * 0.08);
    const filtered = self.noise_filter.processLowpass(raw_noise, cutoff * (1 + chaos_value * self.parameters.magnetar_spin * 0.11), resonance);
    return tanh(filtered * (1 + self.parameters.energy * 2.8)) * env;
}

fn processBody(self: *Self, chaos_value: f64) f64 {
    const amp = self.body_envelope.process();
    const pitch = self.pitch_envelope.process();
    const fm_env = self.fm_envelope.process();
    if (amp <= 0 and pitch <= 0) return 0;
    const start = limit(20, self.sample_rate * 0.42, self.parameters.body_start_hz * map01(self.parameters.energy, 0.84, 1.24));
    const redshifted_end = self.parameters.body_end_hz * map01(self.parameters.redshift, 1.55, 0.28);
    const end = limit(8, self.sample_rate * 0.2, redshifted_end);
    const sweep_position = pow(clamp01(pitch), map01(self.parameters.body_curve, 0.42, 2.9));
    var frequency: f64 = end * pow(@max(1.0001, start / end), sweep_position);
    frequency *= 1 + chaos_value * self.parameters.magnetar_spin * 0.035;
    frequency = limit(8, self.sample_rate * 0.42, frequency);
    const ratio = limit(0.125, 32, self.parameters.fm_ratio);
    self.fm_phase = wrapPhase(self.fm_phase + tau * frequency * ratio * self.inverse_sample_rate);
    const fm_index = self.parameters.fm_amount * map01(self.parameters.energy, 0.28, 7.5) * (0.25 + fm_env * 0.85) * (1 + self.parameters.magnetar_spin * 0.55);
    const fm = sin(self.fm_phase) * fm_index;
    self.body_phase = wrapPhase(self.body_phase + tau * frequency * self.inverse_sample_rate);
    const sine = sin(self.body_phase + fm);
    const weight = 0.5 + 0.5 * sin(self.body_phase * 0.5 + fm * 0.35);
    const triangle = 2 * @abs(2 * (self.body_phase / tau - @floor(self.body_phase / tau + 0.5))) - 1;
    const body = sine * (0.88 - self.parameters.fm_amount * 0.22) + triangle * self.parameters.fm_amount * 0.18 * weight;
    return tanh(body * (1 + self.parameters.drive * 2.2)) * amp;
}

fn processAnnihilation(self: *Self, input: f64, chaos_value: f64) f64 {
    var x: f64 = input;
    const drive = map01(self.parameters.drive, 1, 46) * map01(self.parameters.energy, 0.74, 1.28) * (1 + chaos_value * self.parameters.magnetar_spin * 0.1);
    x *= drive;
    x = tanh(x);
    const fold_amount = clamp01(self.parameters.fold + self.parameters.magnetar_spin * @abs(chaos_value) * 0.08);
    if (fold_amount > 0.0001) {
        const folded = sin(x * pi * (1 + fold_amount * 2.4));
        x = x + (folded - x) * fold_amount;
    }
    if (self.parameters.sample_rate_reduction > 0.001) {
        const hold_samples = 1 + int(@floor(pow(self.parameters.sample_rate_reduction, 2) * 92));
        self.downsample_counter -= 1;
        if (self.downsample_counter <= 0) {
            self.downsample_hold = x;
            self.downsample_counter = hold_samples;
        }
        x = self.downsample_hold;
    }
    if (self.parameters.crush > 0.001) {
        const bits = map01(self.parameters.crush, 16, 4);
        const steps = pow(2, bits);
        x = @round(x * steps) / steps;
    }
    const clip_level = map01(self.parameters.clip, 1, 0.18);
    x = limit(-clip_level, clip_level, x) / clip_level;
    return x;
}

fn processLimiter(self: *Self, input: f64) f64 {
    const magnitude = @abs(input);
    const release = exp(-1 / (self.sample_rate * 0.045));
    self.limiter_envelope = @max(magnitude, self.limiter_envelope * release);
    const over = @max(0, self.limiter_envelope - 0.72);
    const gain = 1 / (1 + over * (4 + self.parameters.energy * 3));
    return tanh(input * gain * 1.08);
}

fn removeDc(self: *Self, input: f64) f64 {
    const output = input - self.dc_block_x + 0.995 * self.dc_block_y;
    self.dc_block_x = input;
    self.dc_block_y = output;
    return output;
}

fn wrapPhase(phase_in: f64) f64 {
    var phase = phase_in;
    if (phase >= tau) {
        phase -= tau * @floor(phase / tau);
    } else if (phase < 0) phase += tau * (1 + @floor(-phase / tau));
    return phase;
}
