//! TREE OF LIFE, the voices of birds, insects, mammals and reptiles.
//! Ported from github.com/deastrobooking/TREEOFLIFE.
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
const bipolarNoise = math.bipolarNoise;
const clamp01 = math.clamp01;
const coefficientFromSeconds = math.coefficientFromSeconds;
const map01 = math.map01;
const exp = math.exp;
const sin = math.sin;
const tan = math.tan;
const Self = @This();

pub const TreeFamily = enum(i32) { bird, insect, mammal, reptile };
pub const BirdModel = enum(i32) { sparrow, crow, owl, hummingbird, woodpecker, parrot, flock, jungle };
pub const InsectModel = enum(i32) { cricket, cicada, wing_buzz, beetle, grasshopper, bee, swarm, alien };
pub const MammalModel = enum(i32) { lion, wolf, dog, monkey, hyena, whale, horse, bat };
pub const ReptileModel = enum(i32) { snake, gecko, crocodile, rattle, scale, turtle, dragon, alien };

pub const Parameters = struct {
    family: i32 = 0,
    model: i32 = 0,
    size: f64 = 0.44,
    pressure: f64 = 0.68,
    gesture: f64 = 0.54,
    body: f64 = 0.62,
    texture: f64 = 0.42,
    chaos: f64 = 0.24,
    decay: f64 = 0.42,
    drive: f64 = 0.34,
    space: f64 = 0.18,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "family", .name = "FAMILY", .labels = &.{ "Bird Syrinx", "Insect Bioacoustic", "Mammal Larynx", "Reptile Hiss" }, .initial = 0 },
    .{ .field = "model", .name = "SPECIES", .labels = &.{ "1", "2", "3", "4", "5", "6", "7", "8" }, .initial = 0 },
    share("size", "SIZE", 44),
    share("pressure", "PRESSURE", 68),
    share("gesture", "GESTURE", 54),
    share("body", "BODY", 62),
    share("texture", "TEXTURE", 42),
    share("chaos", "CHAOS", 24),
    share("decay", "DECAY", 42),
    share("drive", "DRIVE", 34),
    share("space", "SPACE", 18),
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
        const attack = limit(0.000005, 0.08, attack_seconds);
        const decay = limit(0.0002, 16, decay_seconds);
        self.gate_coeff = coefficientFromSeconds(attack * 0.5 + 0.00005, self.sample_rate);
        self.attack_coeff = coefficientFromSeconds(attack, self.sample_rate);
        self.decay_coeff = coefficientFromSeconds(decay, self.sample_rate);
        self.curve = 0.42 + clamp01(curve_amount) * 2.45;
    }

    pub fn trigger(self: *DecayEnvelope, amount: f64) void {
        const limited_amount = limit(0, 1.8, amount);
        self.gate = @max(self.gate, limited_amount);
        self.value = @max(self.value, limited_amount * 0.022);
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
        return pow(limit(0, 1.8, self.value), self.curve);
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
        return out.low + out.band * resonance * 0.2;
    }

    fn processBandpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).band;
    }

    fn processHighpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).high;
    }

    fn processMixed(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64, high_mix: f64) f64 {
        const out = self.process(input, cutoff_hz, resonance);
        const high = clamp01(high_mix);
        return out.low * (0.88 - high * 0.38) + out.band * (0.14 + resonance * 0.3) + out.high * high * 0.58;
    }

    fn hasTail(self: *const StateVariableFilter) bool {
        return @abs(self.ic1eq) > 0.000001 or @abs(self.ic2eq) > 0.000001;
    }

    fn process(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) Outputs {
        const cutoff = limit(8, self.sample_rate * 0.46, cutoff_hz);
        const q = limit(0.42, 18, 0.55 + clamp01(resonance) * 12.5);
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
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
elapsed_seconds: f64 = 0,
pressure_envelope: DecayEnvelope = .{},
transient_envelope: DecayEnvelope = .{},
texture_envelope: DecayEnvelope = .{},
body_envelope: DecayEnvelope = .{},
resonator_a: StateVariableFilter = .{},
resonator_b: StateVariableFilter = .{},
resonator_c: StateVariableFilter = .{},
mouth_filter: StateVariableFilter = .{},
texture_filter: StateVariableFilter = .{},
post_filter: StateVariableFilter = .{},
air_filter: StateVariableFilter = .{},
source_phase_a: f64 = 0,
source_phase_b: f64 = 0,
mod_phase: f64 = 0,
sub_phase: f64 = 0,
impulse_phase_a: f64 = 0,
impulse_phase_b: f64 = 0,
impulse_phase_c: f64 = 0,
swarm_phase_a: f64 = 0,
swarm_phase_b: f64 = 0,
swarm_phase_c: f64 = 0,
noise_low: f64 = 0,
noise_tilt: f64 = 0,
space_memory: f64 = 0,
limiter_envelope: f64 = 0,
dc_block_x: f64 = 0,
dc_block_y: f64 = 0,
random: Random = .{ .seed = 0x545245454f464c46 },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.pressure_envelope.prepare(self.sample_rate);
    self.transient_envelope.prepare(self.sample_rate);
    self.texture_envelope.prepare(self.sample_rate);
    self.body_envelope.prepare(self.sample_rate);
    self.resonator_a.prepare(self.sample_rate);
    self.resonator_b.prepare(self.sample_rate);
    self.resonator_c.prepare(self.sample_rate);
    self.mouth_filter.prepare(self.sample_rate);
    self.texture_filter.prepare(self.sample_rate);
    self.post_filter.prepare(self.sample_rate);
    self.air_filter.prepare(self.sample_rate);
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.trigger_velocity = 1;
    self.elapsed_seconds = 0;
    self.pressure_envelope.reset();
    self.transient_envelope.reset();
    self.texture_envelope.reset();
    self.body_envelope.reset();
    self.resonator_a.reset();
    self.resonator_b.reset();
    self.resonator_c.reset();
    self.mouth_filter.reset();
    self.texture_filter.reset();
    self.post_filter.reset();
    self.air_filter.reset();
    self.source_phase_a = 0;
    self.source_phase_b = 0;
    self.mod_phase = 0;
    self.sub_phase = 0;
    self.impulse_phase_a = 0;
    self.impulse_phase_b = 0;
    self.impulse_phase_c = 0;
    self.swarm_phase_a = 0;
    self.swarm_phase_b = 0;
    self.swarm_phase_c = 0;
    self.noise_low = 0;
    self.noise_tilt = 0;
    self.space_memory = 0;
    self.limiter_envelope = 0;
    self.dc_block_x = 0;
    self.dc_block_y = 0;
}

pub fn trigger(self: *Self, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    self.elapsed_seconds = 0;
    const force = self.trigger_velocity * map01(self.parameters.pressure, 0.54, 1.32);
    self.pressure_envelope.trigger(force);
    self.transient_envelope.trigger(force * (0.55 + self.parameters.texture * 0.55));
    self.texture_envelope.trigger(force * (0.35 + self.parameters.texture * 0.82));
    self.body_envelope.trigger(force * (0.32 + self.parameters.body * 0.96));
    self.source_phase_a = self.random.double() * tau;
    self.source_phase_b = self.random.double() * tau;
    self.sub_phase = self.random.double() * tau;
    self.impulse_phase_a = self.random.double();
    self.impulse_phase_b = self.random.double();
    self.impulse_phase_c = self.random.double();
    self.swarm_phase_a = self.random.double() * tau;
    self.swarm_phase_b = self.random.double() * tau;
    self.swarm_phase_c = self.random.double() * tau;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn next(self: *Self) f64 {
    const source_was_active = self.pressure_envelope.isActive() or self.transient_envelope.isActive() or self.texture_envelope.isActive() or self.body_envelope.isActive();
    if (!source_was_active and !self.hasCircuitTail()) return 0;
    self.mod_phase = wrapPhase(self.mod_phase + tau * map01(self.parameters.chaos, 1.4, 18) * self.inverse_sample_rate);
    const chaos_value = sin(self.mod_phase * 0.73 + self.elapsed_seconds * 0.21) * clamp01(self.parameters.chaos);
    const pressure = self.pressure_envelope.process();
    const transient = self.transient_envelope.process();
    const texture_env = self.texture_envelope.process();
    const body_env = self.body_envelope.process();
    var signal: f64 = 0;
    if (source_was_active) {
        switch (@as(TreeFamily, @fromBackingInt(@intCast(self.familyIndex())))) {
            .bird => {
                signal = self.processBird(pressure, transient, texture_env, body_env, chaos_value);
            },
            .insect => {
                signal = self.processInsect(pressure, transient, texture_env, body_env, chaos_value);
            },
            .mammal => {
                signal = self.processMammal(pressure, transient, texture_env, body_env, chaos_value);
            },
            .reptile => {
                signal = self.processReptile(pressure, transient, texture_env, body_env, chaos_value);
            },
        }
    }
    signal = self.processOutput(signal, chaos_value);
    self.elapsed_seconds += self.inverse_sample_rate;
    return limit(-1, 1, signal);
}

pub fn isActive(self: *const Self) bool {
    return self.pressure_envelope.isActive() or self.transient_envelope.isActive() or self.texture_envelope.isActive() or self.body_envelope.isActive() or self.hasCircuitTail();
}

fn updateCoefficients(self: *Self) void {
    const family = self.familyIndex();
    const model = self.modelIndex();
    const decay_macro = clamp01(self.parameters.decay);
    var family_scale: f64 = 1;
    var attack: f64 = 0.00025;
    if (family == 0) {
        family_scale = if (model == 2) 1.25 else if (model == 6 or model == 7) 1.75 else if (model == 5) 0.72 else 0.58;
        attack = if (model == 2) 0.004 else if (model == 6 or model == 7) 0.008 else 0.00018;
    } else if (family == 1) {
        family_scale = if (model == 1 or model == 6 or model == 7) 1.8 else if (model == 5) 1.1 else 0.46;
        attack = if (model == 1 or model == 6 or model == 7) 0.006 else 0.00006;
    } else if (family == 2) {
        family_scale = if (model == 5) 2.45 else if (model == 0) 1.15 else if (model == 6) 0.84 else 0.72;
        attack = if (model == 5) 0.018 else if (model == 1) 0.004 else if (model == 6) 0.0012 else 0.00038;
    } else {
        family_scale = if (model == 0 or model == 6 or model == 7) 1.48 else if (model == 2 or model == 5) 1.25 else 0.5;
        attack = if (model == 0) 0.0015 else if (model == 2 or model == 5) 0.008 else 0.00012;
    }
    const decay_seconds = map01(decay_macro, 0.028, 2.85) * family_scale;
    const curve = 0.18 + self.parameters.pressure * 0.36;
    self.pressure_envelope.configure(attack, decay_seconds, curve);
    self.transient_envelope.configure(0.000015, limit(0.006, 0.45, decay_seconds * 0.18), 0.2 + self.parameters.texture * 0.6);
    self.texture_envelope.configure(0.00004, limit(0.008, 3.8, decay_seconds * map01(self.parameters.texture, 0.45, 1.35)), 0.26 + self.parameters.chaos * 0.4);
    self.body_envelope.configure(0.00025 + attack * 0.35, limit(0.01, 6.4, decay_seconds * map01(self.parameters.body, 0.72, 1.85)), 0.1 + self.parameters.body * 0.56);
}

fn hasCircuitTail(self: *const Self) bool {
    return self.resonator_a.hasTail() or self.resonator_b.hasTail() or self.resonator_c.hasTail() or self.mouth_filter.hasTail() or self.texture_filter.hasTail() or self.post_filter.hasTail() or self.air_filter.hasTail() or @abs(self.space_memory) > 0.000001 or self.limiter_envelope > 0.000001 or @abs(self.dc_block_y) > 0.000001;
}

fn processBird(self: *Self, pressure_in: f64, transient: f64, texture_env: f64, body_env: f64, chaos_value: f64) f64 {
    var pressure = pressure_in;
    const model = self.modelIndex();
    const size = clamp01(self.parameters.size);
    const gesture = clamp01(self.parameters.gesture);
    const body = clamp01(self.parameters.body);
    const texture = clamp01(self.parameters.texture);
    const pos = self.currentGesturePosition();
    if (model == 4) {
        const peck_rate = map01(gesture, 18, 118) * map01(self.parameters.pressure, 0.82, 1.35);
        const click = self.processImpulseTrain(&self.impulse_phase_a, peck_rate, self.parameters.chaos, 1 + self.parameters.pressure * 2.6);
        const scrape = self.colouredNoise(0.78) * texture * texture_env * 0.25;
        const wood = self.texture_filter.processBandpass(click * transient * 1.6 + scrape, map01(size, 1900, 260), 0.42 + body * 0.45);
        return tanh(wood * (2 + self.parameters.drive * 3));
    }
    if (model == 5) {
        const jump_rate = map01(gesture, 9, 64);
        const jump = @floor(self.elapsed_seconds * jump_rate + self.parameters.chaos * 7);
        const stair = @rem(jump * 0.37 + self.parameters.chaos * 1.9, 1);
        const base_hz = map01(size, 3900, 760) * map01(stair, 0.58, 2.45);
        const mimic = self.processDualSource(base_hz, 1, 0.66 + stair * 0.82, pressure, 0.95 + self.parameters.pressure * 1.4, 0.18 + self.parameters.chaos * 0.24);
        const click = self.processImpulseTrain(&self.impulse_phase_a, jump_rate * 1.75, self.parameters.chaos, 0.35 + texture * 1.8);
        const noisy_formant = self.colouredNoise(0.72) * texture_env * texture * 0.2;
        const formant = self.resonatorBank(mimic * body_env + click * transient + noisy_formant, 0.18 + size * 0.36, body, 0.92, 0.08);
        return self.beakOrMouthFilter(formant, 0.2 + stair * 0.76, 0.42 + self.parameters.pressure * 0.5, size * 0.45);
    }
    if (model == 6) {
        const base_hz = map01(size, 4100, 680) * map01(gesture, 0.78, 1.62);
        const flock = self.flockLayer(pressure, base_hz, 0.28 + self.parameters.chaos * 0.55, texture, chaos_value);
        const air = self.colouredNoise(0.62) * texture_env * texture * 0.34;
        return self.beakOrMouthFilter(self.resonatorBank(flock + air, size * 0.45, body, 0.72, 0.1), gesture, 0.4 + body * 0.52, size);
    }
    if (model == 7) {
        const flock = self.flockLayer(pressure, map01(size, 3600, 420) * map01(gesture, 0.65, 1.55), 0.42 + self.parameters.chaos * 0.48, 0.42 + texture * 0.58, chaos_value);
        const ratchet = self.processImpulseTrain(&self.impulse_phase_a, map01(gesture, 16, 135), self.parameters.chaos, 0.4 + texture * 1.6) * transient;
        const caw = self.processDualSource(map01(size, 880, 160) * map01(self.currentGesturePosition(), 1.28, 0.62), 1, 0.72, pressure * 0.55, 1.2 + self.parameters.pressure, 0.2);
        const canopy = self.colouredNoise(0.64) * texture * texture_env * 0.32;
        return self.beakOrMouthFilter(self.resonatorBank(flock * 0.72 + caw * 0.5 + ratchet + canopy, 0.46 + size * 0.36, body, 0.58, 0.25), 0.28 + gesture * 0.62, 0.32 + body * 0.52, size);
    }
    var bird_size: f64 = size;
    var pitch_hz: f64 = 1200;
    var nonlinearity: f64 = 0.42 + self.parameters.pressure * 0.55;
    var brightness: f64 = 0.7;
    const left_ratio: f64 = 1;
    var right_ratio: f64 = 1.012 + self.parameters.chaos * 0.06;
    if (model == 0) {
        bird_size = size * 0.32;
        const start = map01(size, 5200, 1800);
        const end = start * map01(gesture, 1.2, 2.85);
        pitch_hz = start + (end - start) * pow(pos, 0.58);
        brightness = 0.88;
        nonlinearity *= 0.78;
    } else if (model == 1) {
        bird_size = 0.42 + size * 0.38;
        const bend = sin(pi * pos);
        pitch_hz = map01(size, 720, 230) + bend * map01(gesture, 120, 520) - pos * 140;
        nonlinearity = 0.82 + self.parameters.pressure * 1.35;
        brightness = 0.46;
        right_ratio = 0.78 + self.parameters.chaos * 0.22;
    } else if (model == 2) {
        bird_size = 0.72 + size * 0.28;
        const start = map01(size, 260, 76);
        const end = map01(size, 95, 32);
        pitch_hz = end + (start - end) * exp(-pos * map01(gesture, 2.2, 6.2));
        nonlinearity = 0.28 + self.parameters.pressure * 0.42;
        brightness = 0.22;
        right_ratio = 0.505;
    } else if (model == 3) {
        bird_size = size * 0.18;
        const wing_rate = map01(gesture, 55, 420);
        const am = 0.34 + 0.66 * pow(0.5 + 0.5 * sin(tau * wing_rate * self.elapsed_seconds), 2.4);
        pitch_hz = map01(size, 6400, 1600) * (1 + am * 0.12);
        brightness = 0.94;
        nonlinearity = 0.5 + self.parameters.pressure * 0.92;
        pressure *= am;
    }
    pitch_hz *= 1 + chaos_value * self.parameters.chaos * 0.08;
    const source = self.processDualSource(pitch_hz, left_ratio, right_ratio, pressure, nonlinearity, map01(gesture, 0, 0.18));
    const feather = self.colouredNoise(0.68) * texture * texture_env * (0.15 + brightness * 0.18);
    const resonated = self.resonatorBank(source * body_env + feather, bird_size, body, brightness, if (model == 2) 0.58 else 0.18);
    return self.beakOrMouthFilter(resonated, map01(gesture, 0.18, 0.94), 0.24 + self.parameters.pressure * 0.56, bird_size);
}

fn processInsect(self: *Self, pressure: f64, transient: f64, texture_env: f64, body_env: f64, chaos_value: f64) f64 {
    const model = self.modelIndex();
    const size = clamp01(self.parameters.size);
    const rate = clamp01(self.parameters.gesture);
    const body = clamp01(self.parameters.body);
    const texture = clamp01(self.parameters.texture);
    const body_level = 0.35 + body_env * 0.65;
    if (model == 0) {
        const tooth_rate = map01(rate, 720, 5200);
        const chirp_rate = map01(self.parameters.chaos, 7, 28);
        const chirp_gate: f64 = 0.42 + 0.58 * @as(f64, if (sin(tau * chirp_rate * self.elapsed_seconds) > -0.1) 1 else 0);
        const tooth = self.processImpulseTrain(&self.impulse_phase_a, tooth_rate, self.parameters.chaos, 1 + texture * 2.5);
        const rasp = self.colouredNoise(0.76) * texture * 0.38;
        return self.texture_filter.processBandpass((tooth + rasp) * pressure * chirp_gate, map01(size, 7200, 2600), 0.4 + body * 0.55) * body_level;
    }
    if (model == 1) {
        const tymbal = self.processImpulseTrain(&self.impulse_phase_a, map01(rate, 120, 1250), 0.25 + self.parameters.chaos, 1 + self.parameters.pressure * 4);
        const chorus = self.processImpulseTrain(&self.impulse_phase_b, map01(texture, 180, 1700), self.parameters.chaos, 0.55 + texture);
        const buzz = self.colouredNoise(0.72) * pressure * texture * 0.32;
        const abdomen = self.resonatorBank((tymbal + chorus * 0.54) * pressure + buzz, 0.28 + size * 0.58, body, 0.78, 0.12);
        return tanh(abdomen * (2.2 + self.parameters.pressure * 3.2));
    }
    if (model == 2) {
        const wing_rate = map01(rate, 38, 420);
        const tone_hz = map01(size, 4200, 120);
        const am = pow(0.5 + 0.5 * sin(tau * wing_rate * self.elapsed_seconds), 1 + texture * 4);
        self.source_phase_a = wrapPhase(self.source_phase_a + tau * tone_hz * (1 + chaos_value * 0.06) * self.inverse_sample_rate);
        const whine = sin(self.source_phase_a) * (0.24 + am * 0.86);
        const air = self.colouredNoise(0.58) * texture * 0.18;
        return self.texture_filter.processBandpass((whine + air) * pressure, tone_hz * map01(self.parameters.body, 0.82, 1.42), 0.2 + body * 0.45);
    }
    if (model == 3) {
        const shell_pitch = map01(size, 3200, 430);
        const click = transient * (1 + self.parameters.pressure * 2) + self.processImpulseTrain(&self.impulse_phase_a, map01(self.parameters.chaos, 10, 58), 0.7, 0.22);
        return self.texture_filter.processBandpass(click, shell_pitch, 0.48 + body * 0.44);
    }
    if (model == 4) {
        const scrape_rate = map01(rate, 160, 3600);
        const teeth = self.processImpulseTrain(&self.impulse_phase_a, scrape_rate, self.parameters.chaos, 0.85 + texture * 2.4);
        const dry_grass = self.colouredNoise(0.88) * texture * texture_env;
        const sweep = map01(size, 6400, 900) * map01(self.currentGesturePosition(), 1.45, 0.55);
        return self.texture_filter.processBandpass((teeth + dry_grass * 0.46) * pressure, sweep, 0.3 + body * 0.45);
    }
    if (model == 5) {
        const wing_rate = map01(rate, 38, 230);
        const tone_hz = map01(size, 360, 78);
        const am = 0.3 + 0.7 * pow(0.5 + 0.5 * sin(tau * wing_rate * self.elapsed_seconds), 1.4 + texture * 3);
        self.source_phase_a = wrapPhase(self.source_phase_a + tau * tone_hz * (1 + chaos_value * 0.08) * self.inverse_sample_rate);
        self.source_phase_b = wrapPhase(self.source_phase_b + tau * tone_hz * 2.01 * self.inverse_sample_rate);
        const bass_buzz = (sin(self.source_phase_a) * 0.82 + sin(self.source_phase_b) * 0.18) * am * pressure;
        const wing_air = self.colouredNoise(0.48) * texture * texture_env * 0.24;
        return self.resonatorBank(bass_buzz * body_env + wing_air, 0.54 + size * 0.38, body, 0.34, 0.62);
    }
    if (model == 6) {
        const swarm = self.flockLayer(pressure, map01(size, 5200, 180), 0.35 + self.parameters.chaos * 0.62, texture, chaos_value);
        const swarm_noise = self.colouredNoise(0.7) * texture_env * texture * 0.52;
        return self.resonatorBank(swarm + swarm_noise, size, body, 0.64, 0.1);
    }
    const tymbal = self.processImpulseTrain(&self.impulse_phase_a, map01(rate, 80, 1900), 0.45 + self.parameters.chaos, 1 + texture * 3);
    const sting_tone = self.processDualSource(map01(size, 6000, 260) * map01(self.currentGesturePosition(), 0.62, 1.85), 1, 2.013, pressure, 1.15 + self.parameters.pressure, 0.12 + self.parameters.chaos * 0.22);
    const swarm_air = self.colouredNoise(0.86) * texture_env * (0.2 + texture * 0.44);
    return tanh(self.resonatorBank(sting_tone * 0.42 + tymbal * pressure + swarm_air, size, body, 0.88, 0.18) * (1.2 + self.parameters.drive * 2.8));
}

fn processMammal(self: *Self, pressure_in: f64, transient: f64, texture_env: f64, body_env: f64, chaos_value: f64) f64 {
    var pressure = pressure_in;
    const model = self.modelIndex();
    const size = clamp01(self.parameters.size);
    const gesture = clamp01(self.parameters.gesture);
    const body = clamp01(self.parameters.body);
    const texture = clamp01(self.parameters.texture);
    const pos = self.currentGesturePosition();
    var body_size: f64 = 0.55 + size * 0.45;
    var pitch_hz: f64 = map01(size, 180, 45);
    var growl: f64 = 0.18 + texture * 0.35;
    var roughness: f64 = 0.32 + self.parameters.pressure * 0.7;
    var bright: f64 = 0.35;
    if (model == 0) {
        body_size = 0.7 + size * 0.28;
        pitch_hz = map01(size, 118, 34) * map01(pos, 1.32, 0.58);
        growl = 0.35 + gesture * 0.52;
        roughness = 0.68 + self.parameters.pressure * 0.72;
    } else if (model == 1) {
        body_size = 0.4 + size * 0.34;
        pitch_hz = map01(size, 540, 135) * (1 + sin(pi * pos) * gesture * 1.1);
        growl = 0.1 + texture * 0.24;
        bright = 0.58;
    } else if (model == 2) {
        body_size = 0.35 + size * 0.45;
        pitch_hz = map01(size, 380, 92) * map01(pos, 1.55, 0.72);
        roughness = 0.92 + gesture * 0.6;
        bright = 0.66;
        pressure *= transient * 0.65 + body_env;
    } else if (model == 3) {
        const chatter_rate = map01(gesture, 14, 96);
        const chatter = self.processImpulseTrain(&self.impulse_phase_a, chatter_rate, self.parameters.chaos, 1 + self.parameters.pressure * 1.8);
        pitch_hz = map01(size, 1800, 420) * (1 + chaos_value * 0.12);
        const click_tone = self.processDualSource(pitch_hz, 1, 1.52, pressure * chatter, 0.74 + texture, 0.1);
        return self.resonatorBank(click_tone + self.colouredNoise(0.54) * texture * texture_env * 0.24, size * 0.38, body, 0.72, 0.08);
    } else if (model == 4) {
        const laugh_rate = map01(gesture, 5, 44);
        const laugh_gate = self.processImpulseTrain(&self.impulse_phase_a, laugh_rate, self.parameters.chaos, 1);
        pitch_hz = map01(size, 900, 160) * (1 + chaos_value * 0.22);
        pressure *= 0.35 + laugh_gate * 0.95;
        growl = 0.26 + texture * 0.48;
        bright = 0.68;
    } else if (model == 5) {
        body_size = 1;
        pitch_hz = map01(size, 58, 18) * map01(pos, 1.25, 0.62);
        bright = 0.08;
        growl = 0.16 + gesture * 0.18;
        roughness = 0.2 + self.parameters.pressure * 0.28;
    } else if (model == 6) {
        const breath_burst = self.colouredNoise(0.42) * transient * (0.55 + texture * 0.75);
        const hoof = self.processImpulseTrain(&self.impulse_phase_a, map01(gesture, 7, 28), self.parameters.chaos, 0.45 + self.parameters.pressure * 1.8);
        const chest_hit = self.processDualSource(map01(size, 260, 72), 1, 0.502, pressure * (0.45 + body_env), 0.38 + self.parameters.pressure, 0.06);
        return self.beakOrMouthFilter(self.resonatorBank(breath_burst + hoof * transient + chest_hit, 0.46 + size * 0.48, body, 0.38, 0.48), 0.18 + gesture * 0.52, 0.2 + body * 0.42, 0.5 + size * 0.38);
    } else if (model == 7) {
        const chirp_hz = map01(size, 9800, 2200) * map01(gesture, 0.62, 1.85);
        const chirp = self.processDualSource(chirp_hz, 1, 1.018 + self.parameters.chaos * 0.09, pressure, 0.58 + self.parameters.pressure, 0.16 + self.parameters.chaos * 0.18);
        const wing_tick = self.processImpulseTrain(&self.impulse_phase_a, map01(gesture, 36, 180), self.parameters.chaos, 0.4 + texture * 1.8);
        return self.texture_filter.processBandpass(chirp * body_env + wing_tick * transient + self.colouredNoise(0.74) * texture_env * texture * 0.15, chirp_hz, 0.32 + body * 0.52);
    }
    const source = self.processDualSource(pitch_hz, 1, if (model == 5) 0.505 else 0.996 + self.parameters.chaos * 0.08, pressure, roughness, growl);
    const breath = self.colouredNoise(0.35 + bright * 0.35) * texture * texture_env * (0.18 + self.parameters.pressure * 0.22);
    const chest = self.resonatorBank(source * body_env + breath, body_size, body, bright, if (model == 5) 0.78 else 0.42);
    return self.beakOrMouthFilter(chest, 0.22 + gesture * 0.68, 0.25 + body * 0.55, body_size);
}

fn processReptile(self: *Self, pressure: f64, transient: f64, texture_env: f64, body_env: f64, chaos_value: f64) f64 {
    const model = self.modelIndex();
    const size = clamp01(self.parameters.size);
    const gesture = clamp01(self.parameters.gesture);
    const body = clamp01(self.parameters.body);
    const texture = clamp01(self.parameters.texture);
    if (model == 0) {
        const hiss = self.colouredNoise(0.88) * pressure * map01(self.parameters.pressure, 0.8, 1.8);
        const mouth = self.air_filter.processHighpass(hiss, map01(gesture, 1200, 6800), 0.12 + body * 0.18);
        return self.texture_filter.processBandpass(mouth, map01(size, 8200, 1600), 0.18 + texture * 0.45);
    }
    if (model == 1) {
        const chirp_hz = map01(size, 2600, 540) * map01(gesture, 0.72, 1.8);
        const chirp = self.processDualSource(chirp_hz, 1, 1.018, pressure, 0.72 + self.parameters.pressure, 0.08);
        const tick = transient * self.colouredNoise(0.74) * (0.22 + texture);
        return self.resonatorBank(chirp * body_env + tick, size * 0.35, body, 0.72, 0.08);
    }
    if (model == 2) {
        const freq = map01(size, 96, 22) * map01(self.currentGesturePosition(), 1.18, 0.58);
        self.source_phase_a = wrapPhase(self.source_phase_a + tau * freq * self.inverse_sample_rate);
        self.sub_phase = wrapPhase(self.sub_phase + tau * freq * 0.5 * self.inverse_sample_rate);
        const pulse = sin(self.source_phase_a) * 0.72 + sin(self.sub_phase) * 0.42;
        const air = self.colouredNoise(0.38) * texture * 0.32;
        const bellow = (pulse + air) * pressure * body_env;
        return self.resonatorBank(bellow, 0.82 + size * 0.18, body, 0.16, 0.82);
    }
    if (model == 3) {
        const rate = map01(gesture, 24, 180);
        const rattle_a = self.processImpulseTrain(&self.impulse_phase_a, rate, self.parameters.chaos, 1 + texture);
        const rattle_b = self.processImpulseTrain(&self.impulse_phase_b, rate * 1.37, self.parameters.chaos, 0.72 + texture);
        const shell = (rattle_a + rattle_b) * pressure + self.colouredNoise(0.8) * texture_env * 0.16;
        return self.texture_filter.processBandpass(shell, map01(size, 5200, 820), 0.22 + body * 0.55);
    }
    if (model == 4) {
        const scrape = self.colouredNoise(0.92) * pressure * texture_env;
        const teeth = self.processImpulseTrain(&self.impulse_phase_a, map01(gesture, 80, 2100), self.parameters.chaos, 0.75 + texture * 2.2);
        return self.texture_filter.processHighpass((scrape * 0.65 + teeth) * pressure, map01(size, 580, 120), 0.1 + body * 0.32);
    }
    if (model == 5) {
        const grunt_hz = map01(size, 170, 38) * map01(self.currentGesturePosition(), 1.1, 0.82);
        const throat = self.processDualSource(grunt_hz, 1, 0.505, pressure, 0.45 + self.parameters.pressure * 0.72, 0.05 + texture * 0.1);
        const shell_air = self.colouredNoise(0.34) * texture * texture_env * 0.26;
        return self.resonatorBank(throat * body_env + shell_air, 0.72 + size * 0.26, body, 0.18, 0.68);
    }
    if (model == 6) {
        const hiss = self.colouredNoise(0.84) * pressure * texture;
        const low = self.processDualSource(map01(size, 380, 48), 1, 0.502, pressure, 1 + self.parameters.pressure, 0.22);
        const screech = self.processDualSource(map01(size, 4200, 720) * map01(gesture, 0.65, 1.8), 1, 1.032, pressure * 0.55, 1.2, 0.12);
        return tanh(self.resonatorBank(low * 0.72 + screech * 0.32 + hiss * 0.42, 0.7 + size * 0.28, body, 0.48, 0.58) * (1 + self.parameters.drive * 2.4 + chaos_value * 0.8));
    }
    const rattle = self.processImpulseTrain(&self.impulse_phase_a, map01(gesture, 30, 260), self.parameters.chaos, 0.7 + texture * 2.2);
    const glottis = self.processDualSource(map01(size, 2200, 130) * map01(self.currentGesturePosition(), 1.7, 0.42), 1, 0.501 + self.parameters.chaos * 0.22, pressure, 1.3 + self.parameters.pressure * 1.2, 0.3);
    const acid_hiss = self.colouredNoise(0.92) * pressure * texture * 0.46;
    return tanh(self.resonatorBank(glottis * 0.52 + rattle * transient + acid_hiss, 0.38 + size * 0.5, body, 0.72, 0.34) * (1.5 + self.parameters.drive * 3.6));
}

fn processOutput(self: *Self, input: f64, chaos_value: f64) f64 {
    var x: f64 = input;
    const drive = map01(self.parameters.drive, 1, 18) * map01(self.parameters.pressure, 0.8, 1.22);
    x = tanh(x * drive);
    const cutoff = map01(self.parameters.size, 12500, 3400) * map01(self.parameters.body, 0.85, 1.32) * (1 + chaos_value * self.parameters.chaos * 0.06);
    x = self.post_filter.processMixed(x, cutoff, 0.1 + self.parameters.body * 0.32, 0.1 + self.parameters.texture * 0.24);
    const space = clamp01(self.parameters.space);
    if (space > 0.0001) {
        const decay = 0.96 + space * 0.037;
        const tail_input = self.air_filter.processLowpass(x, map01(self.parameters.size, 7600, 620), 0.12 + space * 0.28);
        self.space_memory = self.space_memory * decay + tail_input * (0.012 + space * 0.03);
        x = x * (1 - space * 0.22) + self.space_memory * space * 0.82;
    } else {
        self.space_memory *= 0.94;
    }
    const magnitude = @abs(x);
    const release = exp(-1 / (self.sample_rate * 0.038));
    self.limiter_envelope = @max(magnitude, self.limiter_envelope * release);
    const over = @max(0, self.limiter_envelope - 0.74);
    const limited = tanh(x / (1 + over * 6) * 1.08);
    const dc_removed = limited - self.dc_block_x + 0.995 * self.dc_block_y;
    self.dc_block_x = limited;
    self.dc_block_y = dc_removed;
    const gain = pow(clamp01(self.parameters.output_gain), 1.45) * 1.18;
    return dc_removed * gain;
}

fn processDualSource(self: *Self, frequency_hz: f64, ratio_a: f64, ratio_b: f64, pressure: f64, nonlinearity: f64, tremor: f64) f64 {
    const tremor_hz = map01(self.parameters.gesture, 3, 34);
    const trem = 1 + sin(self.mod_phase * tremor_hz * 0.031) * tremor;
    const jitter = 1 + bipolarNoise(&self.random) * self.parameters.chaos * 0.0009;
    const frequency = limit(8, self.sample_rate * 0.42, frequency_hz * trem * jitter);
    self.source_phase_a = wrapPhase(self.source_phase_a + tau * frequency * ratio_a * self.inverse_sample_rate);
    self.source_phase_b = wrapPhase(self.source_phase_b + tau * frequency * ratio_b * self.inverse_sample_rate);
    const a = sin(self.source_phase_a);
    const b = sin(self.source_phase_b);
    const membrane = tanh((a * 0.58 + b * 0.42) * map01(nonlinearity, 1, 13));
    const edge = tanh((a - b) * nonlinearity * 2.2);
    return tanh((membrane + edge * 0.22) * map01(self.parameters.pressure, 0.45, 2.4)) * pressure;
}

fn processImpulseTrain(self: *Self, phase: *f64, rate_hz: f64, jitter: f64, sharpness: f64) f64 {
    const safe_rate = limit(0.1, self.sample_rate * 0.42, rate_hz);
    phase.* += safe_rate * self.inverse_sample_rate * (1 + bipolarNoise(&self.random) * clamp01(jitter) * 0.035);
    if (phase.* < 1) return 0;
    phase.* -= @floor(phase.*);
    const polarity: f64 = if (bipolarNoise(&self.random) >= -0.15) 1 else -1;
    const grit = 0.65 + @abs(bipolarNoise(&self.random)) * 0.35;
    return polarity * grit * sharpness;
}

fn resonatorBank(self: *Self, input: f64, body_size: f64, resonance: f64, brightness: f64, low_weight: f64) f64 {
    const size = clamp01(body_size);
    const bright = clamp01(brightness);
    const f1 = map01(size, 1800, 72) * map01(bright, 0.78, 1.25);
    const f2 = map01(size, 3600, 360) * map01(bright, 0.82, 1.52);
    const f3 = map01(size, 7600, 900) * map01(bright, 0.92, 1.78);
    const q = 0.18 + clamp01(resonance) * 0.72;
    const band1 = self.resonator_a.processBandpass(input, f1, q);
    const band2 = self.resonator_b.processBandpass(input, f2, q * 0.82);
    const band3 = self.resonator_c.processBandpass(input, f3, q * 0.65);
    return band1 * (0.88 + low_weight) + band2 * (0.36 + bright * 0.24) + band3 * (0.12 + bright * 0.2) + input * 0.12;
}

fn beakOrMouthFilter(self: *Self, input: f64, open: f64, sharpness: f64, body_size: f64) f64 {
    const mouth_open = clamp01(open);
    const cutoff = map01(mouth_open, 520, 11200) * map01(body_size, 1.18, 0.62);
    const high_mix = map01(mouth_open, 0.08, 0.52);
    return self.mouth_filter.processMixed(input, cutoff, clamp01(sharpness), high_mix);
}

fn colouredNoise(self: *Self, color: f64) f64 {
    const white = bipolarNoise(&self.random);
    const c = clamp01(color);
    self.noise_low += (0.005 + (1 - c) * 0.06) * (white - self.noise_low);
    self.noise_tilt += (0.002 + c * 0.03) * (self.noise_low - self.noise_tilt);
    return white * (0.28 + c * 0.7) + self.noise_low * (0.92 - c * 0.48) + self.noise_tilt * (0.28 + c * 0.2);
}

fn flockLayer(self: *Self, pressure: f64, base_hz: f64, spread: f64, density: f64, chaos_value: f64) f64 {
    const safe_base = limit(20, self.sample_rate * 0.35, base_hz);
    const s = clamp01(spread);
    const d = clamp01(density);
    self.swarm_phase_a = wrapPhase(self.swarm_phase_a + tau * safe_base * (0.72 + s * 0.18) * self.inverse_sample_rate);
    self.swarm_phase_b = wrapPhase(self.swarm_phase_b + tau * safe_base * (1 + s * 0.62) * self.inverse_sample_rate);
    self.swarm_phase_c = wrapPhase(self.swarm_phase_c + tau * safe_base * (1.24 + s * 1.05) * self.inverse_sample_rate);
    const flutter = 0.5 + 0.5 * sin(tau * map01(self.parameters.gesture, 8, 64) * self.elapsed_seconds);
    const pulse = pow(flutter, map01(d, 3, 0.55));
    const voices = sin(self.swarm_phase_a + chaos_value) + sin(self.swarm_phase_b * (1 + chaos_value * 0.012)) * 0.72 + sin(self.swarm_phase_c - chaos_value) * 0.54;
    return tanh(voices * (0.42 + d * 0.48)) * pressure * pulse;
}

fn currentGesturePosition(self: *const Self) f64 {
    const family = self.familyIndex();
    const scale: f64 = if (family == 1) 0.55 else if (family == 2) 0.85 else if (family == 3) 0.72 else 0.48;
    const seconds = map01(self.parameters.decay, 0.03, 2.8) * scale + 0.0001;
    return clamp01(self.elapsed_seconds / seconds);
}

fn familyIndex(self: *const Self) i32 {
    return limitInt(0, 3, self.parameters.family);
}

fn modelIndex(self: *const Self) i32 {
    return limitInt(0, 7, self.parameters.model);
}

fn wrapPhase(phase_in: f64) f64 {
    var phase = phase_in;
    if (phase >= tau) {
        phase -= tau * @floor(phase / tau);
    } else if (phase < 0) phase += tau * (1 + @floor(-phase / tau));
    return phase;
}

fn modelMix(model: i32, target: i32, fallback: f64) f64 {
    return if (model == target) 1 else fallback;
}
