//! Monster Clap, a clap of up to twelve hands.
//! Ported from github.com/deastrobooking/Monster_Clap.
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const maxInt = math.maxInt;
const fl = math.fl;
const int = math.int;
const tanh = math.tanh;
const clamp01 = math.clamp01;
const exp = math.exp;
const sin = math.sin;
const tan = math.tan;
const Self = @This();

const max_layers = 12;
const spring_tank_size = 32768;
const bbd_size = 16384;
const haas_size = 1024;
const StereoSample = struct {
    left: f64 = 0,
    right: f64 = 0,
};

pub const Parameters = struct {
    clap_model: i32 = 0,
    hand_size: f64 = 0.56,
    hand_moisture: f64 = 0.38,
    cupping: f64 = 0.58,
    impact_force: f64 = 0.72,
    layer_count: f64 = 8,
    layer_spread: f64 = 0.026,
    width: f64 = 0.78,
    body_resonance: f64 = 0.38,
    brightness: f64 = 0.68,
    noise_amount: f64 = 0.76,
    snap_amount: f64 = 0.44,
    air_amount: f64 = 0.34,
    attack: f64 = 0.0012,
    decay: f64 = 0.16,
    release: f64 = 0.08,
    noise_decay: f64 = 0.14,
    preamp_drive: f64 = 0.4,
    compression: f64 = 0.34,
    saturation: f64 = 0.52,
    reverb_amount: f64 = 0.16,
    delay_amount: f64 = 0.08,
    output_gain: f64 = 0.85,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "clap_model", .name = "MODEL", .labels = &.{ "Modern", "Bloom 02", "Dry 01", "Studio" }, .initial = 0 },
    share("hand_size", "SIZE", 56),
    share("hand_moisture", "MOISTURE", 38),
    share("cupping", "CUPPING", 58),
    share("impact_force", "FORCE", 72),
    .{ .field = "layer_count", .name = "LAYERS", .min = 1, .max = 12, .initial = 8, .per = 1 },
    .{ .field = "layer_spread", .name = "SPREAD", .min = 0, .max = 1400, .initial = 260, .per = 10000, .digits = 1 },
    share("width", "WIDTH", 78),
    share("body_resonance", "BODY", 38),
    share("brightness", "BRIGHT", 68),
    share("noise_amount", "NOISE", 76),
    share("snap_amount", "SNAP", 44),
    share("air_amount", "AIR", 34),
    .{ .field = "attack", .name = "ATTACK", .min = 5, .max = 500, .initial = 12, .per = 10000, .digits = 1, .log = true },
    .{ .field = "decay", .name = "DECAY", .min = 35, .max = 1800, .initial = 160, .per = 1000, .log = true },
    .{ .field = "release", .name = "RELEASE", .min = 10, .max = 1000, .initial = 80, .per = 1000, .log = true },
    .{ .field = "noise_decay", .name = "NOISE DC", .min = 12, .max = 1200, .initial = 140, .per = 1000, .log = true },
    share("preamp_drive", "DRIVE", 40),
    share("compression", "COMP", 34),
    share("saturation", "SATURATE", 52),
    share("reverb_amount", "REVERB", 16),
    share("delay_amount", "DELAY", 8),
    share("output_gain", "OUTPUT", 85),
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

const ClapLayer = struct {
    active: bool = false,
    delay_seconds: f64 = 0,
    damp_state: f64 = 0,
    polish_state: f64 = 0,
    pan: f64 = 0,
    tone: f64 = 0.5,
    gain: f64 = 1,
    seed: f64 = 0,
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
trigger_age_seconds: f64 = 10,
tail_energy: f64 = 0,
amp_envelope: RcEnvelope = .{},
body_envelope: RcEnvelope = .{},
noise_envelope: RcEnvelope = .{},
transient_envelope: RcEnvelope = .{},
snap_phase: f64 = 0,
cupping_variation: f64 = 0.7,
layers: [12]ClapLayer = @splat(.{}),
cavity_low: f64 = 0,
cavity_band: f64 = 0,
palm_low: f64 = 0,
palm_band: f64 = 0,
impact_low: f64 = 0,
impact_band: f64 = 0,
impact_noise_low: f64 = 0,
clap_band_low: f64 = 0,
clap_band: f64 = 0,
clap_presence_low: f64 = 0,
clap_presence_band: f64 = 0,
clap_low_cut_state: f64 = 0,
air_low: f64 = 0,
skin_low: f64 = 0,
skin_high_state: f64 = 0,
pink0: f64 = 0,
pink1: f64 = 0,
pink2: f64 = 0,
input_transformer_state: f64 = 0,
output_transformer_state: f64 = 0,
compressor_envelope: f64 = 0,
preamp_low_state: f64 = 0,
tone_low_state: f64 = 0,
tone_high_state: f64 = 0,
tape_hysteresis: f64 = 0,
tape_bias_phase: f64 = 0,
ladder_states: [4]f64 = @splat(0),
ladder_g: f64 = 0,
ladder_feedback: f64 = 0,
spring_tank_left: [32768]f64 = @splat(0),
spring_tank_right: [32768]f64 = @splat(0),
spring_index: i32 = 0,
spring_delay_left: i32 = 1000,
spring_delay_right: i32 = 1600,
spring_feedback_left: f64 = 0,
spring_feedback_right: f64 = 0,
spring_damping_left: f64 = 0,
spring_damping_right: f64 = 0,
bbd_delay: [16384]f64 = @splat(0),
bbd_index: i32 = 0,
bbd_delay_samples: i32 = 1200,
bbd_feedback: f64 = 0,
bbd_tone: f64 = 0,
haas_delay: [1024]f64 = @splat(0),
haas_index: i32 = 0,
haas_delay_samples: i32 = 24,
random: Random = .{ .seed = 0x4d434c415044554d },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.amp_envelope.prepare(self.sample_rate);
    self.body_envelope.prepare(self.sample_rate);
    self.noise_envelope.prepare(self.sample_rate);
    self.transient_envelope.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.trigger_age_seconds = 10;
    self.tail_energy = 0;
    self.amp_envelope.reset();
    self.body_envelope.reset();
    self.noise_envelope.reset();
    self.transient_envelope.reset();
    self.snap_phase = 0;
    self.cupping_variation = 0.7;
    for (&self.layers) |*layer| {
        layer.* = .{};
    }
    self.cavity_low = 0;
    self.cavity_band = 0;
    self.palm_low = 0;
    self.palm_band = 0;
    self.impact_low = 0;
    self.impact_band = 0;
    self.impact_noise_low = 0;
    self.clap_band_low = 0;
    self.clap_band = 0;
    self.clap_presence_low = 0;
    self.clap_presence_band = 0;
    self.clap_low_cut_state = 0;
    self.air_low = 0;
    self.skin_low = 0;
    self.skin_high_state = 0;
    self.pink0 = 0;
    self.pink1 = 0;
    self.pink2 = 0;
    self.input_transformer_state = 0;
    self.output_transformer_state = 0;
    self.compressor_envelope = 0;
    self.preamp_low_state = 0;
    self.tone_low_state = 0;
    self.tone_high_state = 0;
    self.tape_hysteresis = 0;
    self.tape_bias_phase = 0;
    @memset(&self.ladder_states, 0);
    @memset(&self.spring_tank_left, 0);
    @memset(&self.spring_tank_right, 0);
    self.spring_index = 0;
    self.spring_feedback_left = 0;
    self.spring_feedback_right = 0;
    self.spring_damping_left = 0;
    self.spring_damping_right = 0;
    @memset(&self.bbd_delay, 0);
    self.bbd_index = 0;
    self.bbd_feedback = 0;
    self.bbd_tone = 0;
    @memset(&self.haas_delay, 0);
    self.haas_index = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    self.trigger_age_seconds = 0;
    self.amp_envelope.trigger(self.trigger_velocity);
    self.body_envelope.trigger(self.trigger_velocity);
    self.noise_envelope.trigger(self.trigger_velocity);
    self.transient_envelope.trigger(self.trigger_velocity);
    self.cupping_variation = self.parameters.cupping * (0.72 + self.random.float() * 0.52);
    const count = self.getActiveLayerCount();
    const spread = self.parameters.layer_spread;
    const spread_normalised = clamp01(spread / 0.14);
    for (0..max_layers) |index| {
        const layer = &self.layers[index];
        layer.active = @as(i32, @intCast(index)) < count;
        layer.delay_seconds = if (@as(i32, @intCast(index)) == 0) 0 else (0.0028 + fl(index) * 0.0046 + fl(index % 3) * 0.0017 + self.random.float() * (0.003 + spread_normalised * 0.006)) * (0.55 + spread_normalised * 1.75);
        layer.damp_state = 0;
        layer.polish_state = 0;
        layer.pan = @as(f64, if (index % 2 == 0) -1 else 1) * (0.08 + fl(index) / fl(max_layers) * 0.72);
        layer.tone = self.random.float();
        layer.seed = self.random.float() * 2 - 1;
        layer.gain = (1 + self.random.float() * 0.28) / @sqrt(1 + fl(index) * 0.24);
    }
    self.snap_phase = self.random.float() * tau;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) StereoSample {
    const amp_amount = self.amp_envelope.process();
    const body_amount = self.body_envelope.process();
    const noise_amount = self.noise_envelope.process();
    const transient_amount = self.transient_envelope.process();
    const source_active = self.amp_envelope.isActive() or self.body_envelope.isActive() or self.noise_envelope.isActive() or self.transient_envelope.isActive();
    if (!source_active and !self.hasCircuitTail()) return .{};
    var signal: f64 = 0;
    if (source_active) {
        const impact = self.generatePalmImpact(amp_amount, transient_amount);
        const cavity = self.generateCavityResonance(impact, body_amount);
        const ensemble = self.generateLayeredClaps(amp_amount);
        const skin = self.generateSkinNoise(noise_amount);
        const air = self.generateAirNoise(noise_amount);
        const snap = self.generateFingerSnap(transient_amount);
        signal = impact * 0.18 + cavity * 0.16 + ensemble * modelScale(self.parameters.clap_model, 0.82, 0.72, 0.64, 0.76) + skin * (0.28 + self.parameters.hand_moisture * 0.1) + air * self.parameters.air_amount * 0.28 + snap * 0.15;
    }
    signal = self.vintagePreamp(signal);
    signal = self.modelDriveStage(signal);
    signal = self.ladderLowpass(signal);
    signal = self.toneShaper(signal);
    signal = self.opticalCompressor(signal);
    signal = self.tapeSaturation(signal);
    signal = self.outputTransformer(signal);
    var stereo: StereoSample = self.processSpace(signal);
    const output_gain = self.parameters.output_gain;
    stereo.left = limit(-1, 1, stereo.left * output_gain);
    stereo.right = limit(-1, 1, stereo.right * output_gain);
    const instant_energy = (@abs(stereo.left) + @abs(stereo.right)) * 0.5;
    self.tail_energy = self.tail_energy * 0.9994 + instant_energy * 0.0006;
    self.trigger_age_seconds += self.inverse_sample_rate;
    return stereo;
}

pub fn isActive(self: *const Self) bool {
    return self.amp_envelope.isActive() or self.body_envelope.isActive() or self.noise_envelope.isActive() or self.transient_envelope.isActive() or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    self.amp_envelope.setAttackSeconds(self.parameters.attack);
    self.amp_envelope.setDecaySeconds(@max(0.018, self.parameters.decay * 0.72 + self.parameters.release * 0.1));
    self.body_envelope.setAttackSeconds(0.0008 + self.parameters.cupping * 0.002);
    self.body_envelope.setDecaySeconds(0.028 + self.parameters.decay * 0.3 + self.parameters.cupping * 0.05);
    self.noise_envelope.setAttackSeconds(0.00005);
    self.noise_envelope.setDecaySeconds(limit(0.012, 1.8, self.parameters.noise_decay * (0.82 + self.parameters.layer_spread * 1.8)));
    self.transient_envelope.setAttackSeconds(0.00001);
    self.transient_envelope.setDecaySeconds(0.0012 + self.parameters.impact_force * 0.01 + self.parameters.snap_amount * 0.006);
    const cutoff = limit(120, self.sample_rate * 0.45, parameterToFrequency(self.parameters.brightness));
    const resonance = 0.08 + self.parameters.saturation * 0.42 + modelScale(self.parameters.clap_model, 0.08, 0.04, 0.2, 0.07);
    const g = tan(pi * cutoff / self.sample_rate);
    self.ladder_g = g / (1 + g);
    self.ladder_feedback = 0.15 + resonance * 3.15;
    self.spring_delay_left = limitInt(32, spring_tank_size - 1, int(self.sample_rate * (0.012 + self.parameters.cupping * 0.013)));
    self.spring_delay_right = limitInt(32, spring_tank_size - 1, int(self.sample_rate * (0.017 + self.parameters.body_resonance * 0.018)));
    self.bbd_delay_samples = limitInt(16, bbd_size - 1, int(self.sample_rate * (0.0016 + self.parameters.delay_amount * 0.031)));
    self.haas_delay_samples = limitInt(1, haas_size - 1, int(self.sample_rate * (0.00018 + self.parameters.width * 0.0018)));
}

fn hasCircuitTail(self: *const Self) bool {
    return self.tail_energy > 0.000006 or @abs(self.output_transformer_state) > 0.000003 or self.compressor_envelope > 0.000003 or @abs(self.spring_feedback_left) > 0.000003 or @abs(self.spring_feedback_right) > 0.000003 or @abs(self.bbd_feedback) > 0.000003;
}

fn getActiveLayerCount(self: *const Self) i32 {
    var count: i32 = limitInt(1, max_layers, int(@round(self.parameters.layer_count)));
    if (self.parameters.clap_model == 0) {
        count = limitInt(1, max_layers, count + 2);
    } else if (self.parameters.clap_model == 2) count = limitInt(1, max_layers, count - 1);
    return count;
}

fn generatePalmImpact(self: *Self, amp_amount: f64, transient_amount: f64) f64 {
    const hand_size = clamp01(self.parameters.hand_size);
    const force = clamp01(self.parameters.impact_force);
    const wet = clamp01(self.parameters.hand_moisture);
    const brightness = clamp01(self.parameters.brightness);
    const model = limitInt(0, 3, self.parameters.clap_model);
    const raw = self.whiteNoise() * 0.78 + self.pinkNoise() * 0.22;
    const smoothing = 0.1 + hand_size * 0.08 + wet * 0.08;
    self.impact_noise_low += smoothing * (raw - self.impact_noise_low);
    const edge = raw - self.impact_noise_low * (0.82 + wet * 0.16);
    const slap_frequency = modelScale(model, 1450, 1220, 2100, 1650) + brightness * modelScale(model, 2600, 1800, 3600, 2400) + force * 520;
    const slap_q = 0.55 + brightness * 1.15 + force * 0.55;
    const slap = self.processResonator(edge, slap_frequency, slap_q, &self.impact_low, &self.impact_band);
    const bite_frequency = 4200 + brightness * 6200 + force * 1100;
    const bite = self.processResonator(edge + raw * 0.12, bite_frequency, 0.38 + brightness * 0.72, &self.clap_presence_low, &self.clap_presence_band);
    const strike_envelope = limit(0, 1.5, transient_amount * 0.86 + amp_amount * 0.18);
    const collision = tanh((edge * 0.34 + slap * 1.18 + bite * 0.36) * (1.15 + force * 2.15));
    const tick = self.whiteNoise() * transient_amount * (0.24 + force * 0.48);
    return (collision + tick) * strike_envelope * (0.36 + force * 0.88);
}

fn generateCavityResonance(self: *Self, input: f64, body_amount: f64) f64 {
    const cup = clamp01(self.cupping_variation);
    const body = clamp01(self.parameters.body_resonance);
    const brightness = clamp01(self.parameters.brightness);
    const model = limitInt(0, 3, self.parameters.clap_model);
    const cavity_frequency = modelScale(model, 720, 880, 1120, 820) + cup * modelScale(model, 760, 500, 940, 680) + body * modelScale(model, 560, 420, 700, 520) + brightness * 340;
    const cavity_q = 0.65 + cup * 2.35 + body * 1.15;
    const excited_input = input + self.pinkNoise() * body_amount * 0.12 + self.whiteNoise() * body_amount * 0.04;
    const cavity = self.processResonator(excited_input, cavity_frequency, cavity_q, &self.cavity_low, &self.cavity_band);
    const palm_frequency = modelScale(model, 1900, 1550, 2600, 2100) + brightness * modelScale(model, 3600, 2800, 5200, 3900) + self.parameters.hand_moisture * 520;
    const palm = self.processResonator(excited_input, palm_frequency, 0.72 + brightness * 1.65, &self.palm_low, &self.palm_band);
    return (cavity * (0.4 + cup * 0.24) + palm * 0.46 + input * 0.08) * body_amount * (0.34 + body * 0.56);
}

fn generateLayeredClaps(self: *Self, amp_amount: f64) f64 {
    var output: f64 = 0;
    const count = self.getActiveLayerCount();
    const decay = 0.024 + self.parameters.decay * modelScale(self.parameters.clap_model, 0.46, 0.34, 0.24, 0.38);
    const force = clamp01(self.parameters.impact_force);
    const wet = clamp01(self.parameters.hand_moisture);
    const brightness = clamp01(self.parameters.brightness);
    const model = limitInt(0, 3, self.parameters.clap_model);
    for (0..@intCast(count)) |index| {
        const layer = &self.layers[index];
        if (!layer.active) continue;
        const layer_time = self.trigger_age_seconds - layer.delay_seconds;
        if (layer_time < 0) continue;
        if (layer_time > 1.5) {
            layer.active = false;
            continue;
        }
        const rise: f64 = if (layer_time < 0.0018) layer_time / 0.0018 else 1;
        const layer_env = rise * exp(-layer_time / (decay * (0.76 + layer.tone * 0.58)));
        const raw = self.whiteNoise() * 0.66 + self.pinkNoise() * 0.34;
        const damping_coeff = 0.065 + wet * 0.15 + layer.tone * 0.045;
        layer.damp_state += damping_coeff * (raw - layer.damp_state);
        const hand_scrape = raw - layer.damp_state * (0.74 + wet * 0.18);
        const polish_coeff = 0.16 + brightness * 0.34 + force * 0.1;
        layer.polish_state += polish_coeff * (hand_scrape - layer.polish_state);
        const edge = hand_scrape - layer.polish_state * (0.18 + wet * 0.16);
        const band_frequency = modelScale(model, 1120, 960, 1760, 1340) + layer.tone * modelScale(model, 2600, 1850, 4200, 3100) + brightness * 1180 + layer.seed * 160;
        const band = self.processResonator(edge, band_frequency, 0.55 + layer.tone * 0.6 + brightness * 0.62, &self.clap_band_low, &self.clap_band);
        const presence = self.processResonator(edge + band * 0.18, limit(120, self.sample_rate * 0.42, band_frequency * 2.12), 0.42 + brightness * 0.58, &self.clap_presence_low, &self.clap_presence_band);
        const grain = tanh((edge * 0.3 + band * 1.12 + presence * 0.36) * (1.12 + force * 1.68 + self.parameters.noise_amount * 0.72));
        const front_edge: f64 = if (layer_time < 0.0028) self.whiteNoise() * (1 - layer_time / 0.0028) * (0.16 + force * 0.36) else 0;
        const position_gain = 1 + @abs(layer.pan) * self.parameters.width * 0.12;
        output += (grain + front_edge) * layer_env * layer.gain * position_gain;
    }
    const normalise = 1 / @sqrt(fl(maxInt(1, count)));
    return output * (0.42 + amp_amount * 0.58) * (0.74 + self.parameters.noise_amount * 0.44) * normalise * modelScale(self.parameters.clap_model, 1.26, 1.08, 0.96, 1.16);
}

fn generateSkinNoise(self: *Self, noise_amount: f64) f64 {
    if (self.parameters.noise_amount <= 0.000001 or noise_amount <= 0.000001) return 0;
    const wet = clamp01(self.parameters.hand_moisture);
    const raw = self.pinkNoise();
    const smooth_coeff = 0.012 + wet * 0.16;
    self.skin_low += smooth_coeff * (raw - self.skin_low);
    const high = raw - self.skin_low;
    self.skin_high_state = self.skin_high_state * (0.44 + wet * 0.34) + high * (0.56 - wet * 0.24);
    const scratch = self.skin_high_state * (1 - wet * 0.35);
    const slap_wetness = tanh(self.skin_low * (2 + wet * 4)) * wet;
    return (scratch * (0.84 + self.parameters.brightness * 0.28) + slap_wetness * 0.24) * noise_amount * self.parameters.noise_amount;
}

fn generateAirNoise(self: *Self, noise_amount: f64) f64 {
    const raw = self.whiteNoise();
    const coeff = 0.012 + self.parameters.cupping * 0.036 + self.parameters.hand_size * 0.018;
    self.air_low += coeff * (raw - self.air_low);
    const turbulence = raw - self.air_low * (0.72 + self.parameters.hand_size * 0.18);
    return (turbulence * 0.34 + self.air_low * 0.18) * noise_amount * (0.48 + self.parameters.cupping * 0.52);
}

fn generateFingerSnap(self: *Self, transient_amount: f64) f64 {
    if (self.parameters.snap_amount <= 0.000001 or transient_amount <= 0.000001) return 0;
    const frequency = 1800 + self.parameters.brightness * 6400 + self.parameters.impact_force * 1800;
    self.snap_phase += tau * frequency * self.inverse_sample_rate;
    if (self.snap_phase >= tau) self.snap_phase -= tau * @floor(self.snap_phase / tau);
    const click = sin(self.snap_phase) * 0.3 + sin(self.snap_phase * 2.01) * 0.08 + self.whiteNoise() * 0.62;
    return click * transient_amount * self.parameters.snap_amount * (0.38 + self.parameters.impact_force * 0.68);
}

fn processResonator(self: *Self, input: f64, frequency_hz: f64, q: f64, low_state: *f64, band_state: *f64) f64 {
    const clamped_frequency_hz = limit(20, self.sample_rate * 0.45, frequency_hz);
    const frequency = limit(0.001, 1.86, 2 * sin(pi * clamped_frequency_hz * self.inverse_sample_rate));
    const damping = 1 / limit(0.25, 30, q);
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

fn pinkNoise(self: *Self) f64 {
    const white = self.whiteNoise();
    self.pink0 = 0.99886 * self.pink0 + white * 0.0555179;
    self.pink1 = 0.99332 * self.pink1 + white * 0.0750759;
    self.pink2 = 0.969 * self.pink2 + white * 0.153852;
    return (self.pink0 + self.pink1 + self.pink2 + white * 0.33333) * 0.46;
}

fn vintagePreamp(self: *Self, x: f64) f64 {
    const drive = 1 + self.parameters.preamp_drive * 8;
    const transformer = tanh(x * drive);
    self.input_transformer_state = self.input_transformer_state * 0.992 + transformer * 0.008;
    self.preamp_low_state = self.preamp_low_state * 0.986 + transformer * 0.014;
    return transformer + self.input_transformer_state * (0.06 + self.parameters.preamp_drive * 0.17) + self.preamp_low_state * self.parameters.body_resonance * 0.035;
}

fn modelDriveStage(self: *Self, x: f64) f64 {
    const model = limitInt(0, 3, self.parameters.clap_model);
    if (model == 1) {
        const positive = softClip(x, 1.4 + self.parameters.saturation * 3.2);
        const negative = -softClip(-x * 0.72, 1.2 + self.parameters.saturation * 2);
        return (positive + negative) * 0.55;
    }
    if (model == 2) {
        var brittle: f64 = x * (1 + self.parameters.saturation * 4.2);
        if (brittle > 0.46) {
            brittle = 0.46 + (brittle - 0.46) * 0.22;
        } else if (brittle < -0.46) brittle = -0.46 + (brittle + 0.46) * 0.22;
        return brittle;
    }
    const drive = if (model == 3) 1 + self.parameters.saturation * 1.6 else 1 + self.parameters.saturation * 3.8;
    return softClip(x, drive);
}

fn ladderLowpass(self: *Self, x: f64) f64 {
    var input: f64 = tanh(x * (1 + self.parameters.preamp_drive * 1.4) - self.ladder_feedback * self.ladder_states[3]);
    for (&self.ladder_states) |*state| {
        const stage_input = tanh(input);
        state.* += self.ladder_g * (stage_input - state.*);
        input = state.*;
    }
    const filtered = self.ladder_states[3];
    const dry = modelScale(self.parameters.clap_model, 0.7, 0.68, 0.58, 0.74);
    return x * dry + filtered * (1 - dry);
}

fn toneShaper(self: *Self, x: f64) f64 {
    const low_cut_coeff = 0.0028 + self.parameters.hand_size * 0.008 + self.parameters.body_resonance * 0.004;
    self.clap_low_cut_state += low_cut_coeff * (x - self.clap_low_cut_state);
    const cleaned = x - self.clap_low_cut_state * (0.48 + (1 - self.parameters.body_resonance) * 0.18);
    const low_coeff = 0.004 + self.parameters.body_resonance * 0.014;
    self.tone_low_state += low_coeff * (cleaned - self.tone_low_state);
    const high_coeff = 0.08 + self.parameters.brightness * 0.42;
    self.tone_high_state += high_coeff * (cleaned - self.tone_high_state);
    const high = cleaned - self.tone_high_state;
    const body_boost = self.parameters.body_resonance * modelScale(self.parameters.clap_model, 0.12, 0.08, 0.04, 0.1);
    const bright_boost = (self.parameters.brightness - 0.3) * modelScale(self.parameters.clap_model, 1.08, 0.88, 1.36, 0.96);
    return cleaned + self.tone_low_state * body_boost + high * bright_boost;
}

fn opticalCompressor(self: *Self, x: f64) f64 {
    const sidechain = @abs(x);
    const attack_coeff = exp(-self.inverse_sample_rate / 0.004);
    const release_coeff = exp(-self.inverse_sample_rate / (0.11 + self.parameters.release * 0.2));
    const coeff = if (sidechain > self.compressor_envelope) attack_coeff else release_coeff;
    self.compressor_envelope = coeff * self.compressor_envelope + (1 - coeff) * sidechain;
    const ratio = 5 + self.parameters.compression * 10;
    const reduction = 1 / (1 + self.compressor_envelope * self.parameters.compression * ratio);
    const makeup = 1 + self.parameters.compression * 0.75;
    return x * reduction * makeup;
}

fn tapeSaturation(self: *Self, x: f64) f64 {
    const drive = 1 + self.parameters.saturation * 2.6;
    const magnetized = tanh(x * drive);
    self.tape_hysteresis = self.tape_hysteresis * 0.88 + magnetized * 0.12;
    self.tape_bias_phase += tau * 28000 * self.inverse_sample_rate;
    if (self.tape_bias_phase >= tau) self.tape_bias_phase -= tau * @floor(self.tape_bias_phase / tau);
    const bias = sin(self.tape_bias_phase) * 0.006;
    const even = self.tape_hysteresis * self.tape_hysteresis * (0.02 + self.parameters.saturation * 0.045);
    return tanh((self.tape_hysteresis + bias) * 1.35) + even;
}

fn outputTransformer(self: *Self, x: f64) f64 {
    const saturated = tanh(x * (0.9 + self.parameters.preamp_drive * 0.35));
    self.output_transformer_state = self.output_transformer_state * 0.93 + saturated * 0.07;
    return self.output_transformer_state;
}

fn processSpace(self: *Self, x: f64) StereoSample {
    const bbd_tap = @rem(self.bbd_index + bbd_size - self.bbd_delay_samples, bbd_size);
    var delayed: f64 = self.bbd_delay[@intCast(bbd_tap)];
    self.bbd_tone += 0.14 * (delayed - self.bbd_tone);
    delayed = self.bbd_tone;
    self.bbd_feedback = self.bbd_feedback * 0.62 + delayed * 0.38;
    self.bbd_delay[@intCast(self.bbd_index)] = x + self.bbd_feedback * self.parameters.delay_amount * 0.26;
    self.bbd_index = @rem(self.bbd_index + 1, bbd_size);
    const spring_read_left = @rem(self.spring_index + spring_tank_size - self.spring_delay_left, spring_tank_size);
    const spring_read_right = @rem(self.spring_index + spring_tank_size - self.spring_delay_right, spring_tank_size);
    var spring_left: f64 = self.spring_tank_left[@intCast(spring_read_left)];
    var spring_right: f64 = self.spring_tank_right[@intCast(spring_read_right)];
    self.spring_damping_left += 0.18 * (spring_left - self.spring_damping_left);
    self.spring_damping_right += 0.15 * (spring_right - self.spring_damping_right);
    spring_left = self.spring_damping_left;
    spring_right = self.spring_damping_right;
    const reverb_feedback = 0.36 + self.parameters.reverb_amount * 0.3;
    self.spring_feedback_left = spring_left * reverb_feedback;
    self.spring_feedback_right = spring_right * reverb_feedback;
    self.spring_tank_left[@intCast(self.spring_index)] = x * 0.38 + self.spring_feedback_right * 0.48;
    self.spring_tank_right[@intCast(self.spring_index)] = x * 0.34 + self.spring_feedback_left * 0.52;
    self.spring_index = @rem(self.spring_index + 1, spring_tank_size);
    const haas_tap = @rem(self.haas_index + haas_size - self.haas_delay_samples, haas_size);
    const haas = self.haas_delay[@intCast(haas_tap)];
    self.haas_delay[@intCast(self.haas_index)] = x;
    self.haas_index = @rem(self.haas_index + 1, haas_size);
    const dry = x + delayed * self.parameters.delay_amount * 0.34;
    const width = self.parameters.width;
    const side = (haas - x) * width * 0.34;
    const wet = self.parameters.reverb_amount;
    var sample: StereoSample = .{};
    sample.left = dry + side + spring_left * wet * 0.58;
    sample.right = dry - side + spring_right * wet * 0.58;
    return sample;
}

fn modelScale(model: i32, monster: f64, classic808: f64, tight606: f64, studio: f64) f64 {
    if (model == 1) return classic808;
    if (model == 2) return tight606;
    if (model == 3) return studio;
    return monster;
}

fn softClip(x: f64, drive: f64) f64 {
    const driven = x * drive;
    return tanh(driven) / tanh(drive);
}

fn parameterToFrequency(normalised: f64) f64 {
    const amount = clamp01(normalised);
    return 800 + 15000 * amount * amount;
}
