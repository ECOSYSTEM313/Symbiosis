//! Water Temple, drums made of drops, bubbles and waves.
//! Ported from github.com/deastrobooking/Water_Temple.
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
const pow = math.pow;
const tanh = math.tanh;
const bipolarNoise = math.bipolarNoise;
const clamp01 = math.clamp01;
const map01 = math.map01;
const exp = math.exp;
const sin = math.sin;
const cos = math.cos;
const tan = math.tan;
const Self = @This();

const snare_filter_count = 24;
const secondary_bubble_count = 18;
const cavity_line_count = 4;
const max_cavity_delay_samples = 32768;
pub const VoiceType = enum(i32) { midi_map, kick, snare, hat, rock, hand_slap, wave };

pub const Parameters = struct {
    voice_mode: i32 = 0,
    size: f64 = 22,
    jaggedness: f64 = 0.45,
    cavitation: f64 = 0.72,
    wobble: f64 = 0.48,
    water_depth: f64 = 0.58,
    turbulence: f64 = 0.58,
    decay: f64 = 0.54,
    wave_rate: f64 = 0.25,
    wave_depth: f64 = 0.34,
    wake: f64 = 0.62,
    water_ir: f64 = 0.42,
    quad_lfo_rate: f64 = 0.18,
    quad_lfo_wet: f64 = 0.34,
    master_attack: f64 = 0.01,
    master_decay: f64 = 0.22,
    master_sustain: f64 = 0.72,
    master_release: f64 = 0.48,
    drive: f64 = 0.42,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "voice_mode", .name = "VOICE", .labels = &.{ "MIDI Map", "Kick", "Snare", "Hat", "Rock", "Wave", "Hand Slap" }, .initial = 0 },
    .{ .field = "size", .name = "SIZE", .min = 1, .max = 450, .initial = 220, .per = 10, .digits = 1, .log = true },
    share("jaggedness", "SHAPE", 45),
    share("cavitation", "CAVITATE", 72),
    share("wobble", "WOBBLE", 48),
    share("water_depth", "DEPTH", 58),
    share("turbulence", "DISTURB", 58),
    share("decay", "DECAY", 54),
    .{ .field = "wave_rate", .name = "WAVE HZ", .min = 3, .max = 300, .initial = 25, .digits = 2, .log = true },
    share("wave_depth", "WAVE", 34),
    share("wake", "WAKE", 62),
    share("water_ir", "WATER IR", 42),
    .{ .field = "quad_lfo_rate", .name = "LFO HZ", .min = 1, .max = 1200, .initial = 18, .digits = 2, .log = true },
    share("quad_lfo_wet", "LFO MIX", 34),
    .{ .field = "master_attack", .name = "ATTACK", .min = 5, .max = 20000, .initial = 100, .per = 10000, .digits = 1, .log = true },
    .{ .field = "master_decay", .name = "ENV DEC", .min = 5, .max = 4000, .initial = 220, .per = 1000, .log = true },
    share("master_sustain", "SUSTAIN", 72),
    .{ .field = "master_release", .name = "RELEASE", .min = 10, .max = 6000, .initial = 480, .per = 1000, .log = true },
    share("drive", "DRIVE", 42),
    share("output_gain", "OUTPUT", 82),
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

    fn processHighpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).high;
    }

    fn processBandpass(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) f64 {
        return self.process(input, cutoff_hz, resonance).band;
    }

    fn hasTail(self: *const StateVariableFilter) bool {
        return @abs(self.ic1eq) > 0.000001 or @abs(self.ic2eq) > 0.000001;
    }

    fn process(self: *StateVariableFilter, input: f64, cutoff_hz: f64, resonance: f64) Outputs {
        const cutoff = limit(8, self.sample_rate * 0.46, cutoff_hz);
        const q = limit(0.45, 32, 0.55 + resonance * 22);
        const k = 1 / q;
        const g = tan(pi * cutoff / self.sample_rate);
        const a1 = 1 / (1 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;
        const v3 = input - self.ic2eq;
        const v1 = a1 * self.ic1eq + a2 * v3;
        const v2 = self.ic2eq + a2 * self.ic1eq + a3 * v3;
        self.ic1eq = limit(-18, 18, 2 * v1 - self.ic1eq);
        self.ic2eq = limit(-18, 18, 2 * v2 - self.ic2eq);
        var output: Outputs = .{};
        output.low = v2;
        output.band = v1;
        output.high = input - k * v1 - v2;
        return output;
    }
};

const FirstOrderAllpass = struct {
    z: f64 = 0,

    pub fn reset(self: *FirstOrderAllpass) void {
        self.z = 0;
    }

    fn process(self: *FirstOrderAllpass, input: f64, coefficient: f64) f64 {
        const a = limit(-0.88, 0.88, coefficient);
        const output = -a * input + self.z;
        self.z = input + a * output;
        return output;
    }
};

const MasterEnvelope = struct {
    pub const Stage = enum(i32) { idle, attack, decay, sustain, release };
    sample_rate: f64 = 44100,
    attack_samples: f64 = 1,
    decay_samples: f64 = 1,
    sustain: f64 = 0.72,
    release_samples: f64 = 1,
    value: f64 = 0,
    release_start: f64 = 0,
    trigger_amount: f64 = 1,
    samples_in_stage: i32 = 0,
    stage: Stage = .idle,

    pub fn prepare(self: *MasterEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.configure(0.01, 0.22, 0.72, 0.48);
        self.reset();
    }

    pub fn reset(self: *MasterEnvelope) void {
        self.value = 0;
        self.release_start = 0;
        self.trigger_amount = 1;
        self.samples_in_stage = 0;
        self.stage = .idle;
    }

    fn configure(self: *MasterEnvelope, attack_seconds: f64, decay_seconds: f64, sustain_level: f64, release_seconds: f64) void {
        self.attack_samples = @max(1, attack_seconds * self.sample_rate);
        self.decay_samples = @max(1, decay_seconds * self.sample_rate);
        self.sustain = limit(0, 1, sustain_level);
        self.release_samples = @max(1, release_seconds * self.sample_rate);
    }

    pub fn trigger(self: *MasterEnvelope, amount: f64) void {
        self.trigger_amount = limit(0, 1.25, amount);
        self.samples_in_stage = 0;
        self.stage = .attack;
    }

    pub fn release(self: *MasterEnvelope) void {
        if (self.stage != .idle and self.stage != .release) {
            self.release_start = self.value;
            self.samples_in_stage = 0;
            self.stage = .release;
        }
    }

    fn process(self: *MasterEnvelope) f64 {
        switch (self.stage) {
            .idle => {
                self.value = 0;
            },
            .attack => {
                const progress = limit(0, 1, fl(self.samples_in_stage) / self.attack_samples);
                self.value = progress;
                self.samples_in_stage += 1;
                if (fl(self.samples_in_stage) >= self.attack_samples) {
                    self.value = 1;
                    self.samples_in_stage = 0;
                    self.stage = .decay;
                }
            },
            .decay => {
                const progress = limit(0, 1, fl(self.samples_in_stage) / self.decay_samples);
                self.value = 1 + (self.sustain - 1) * progress;
                self.samples_in_stage += 1;
                if (fl(self.samples_in_stage) >= self.decay_samples) {
                    self.value = self.sustain;
                    self.samples_in_stage = 0;
                    self.stage = .sustain;
                }
            },
            .sustain => {
                self.value = self.sustain;
            },
            .release => {
                const progress = limit(0, 1, fl(self.samples_in_stage) / self.release_samples);
                const fall = 1 - progress;
                self.value = self.release_start * fall * fall;
                self.samples_in_stage += 1;
                if (fl(self.samples_in_stage) >= self.release_samples or self.value <= 0.000001) {
                    self.value = 0;
                    self.samples_in_stage = 0;
                    self.stage = .idle;
                }
            },
        }
        return self.value * self.trigger_amount;
    }

    pub fn isActive(self: *const MasterEnvelope) bool {
        return self.stage != .idle or self.value > 0.000001;
    }
};

const ActiveVoice = struct {
    type_: VoiceType = .kick,
    active: bool = false,
    age_seconds: f64 = 0,
    duration_seconds: f64 = 0.5,
    radius_mm: f64 = 10,
    jaggedness: f64 = 0.4,
    velocity: f64 = 1,
    start_hz: f64 = 120,
    end_hz: f64 = 40,
    wobble_hz: f64 = 12,
    phase_a: f64 = 0,
    phase_b: f64 = 0,
    wobble_phase: f64 = 0,
};

const SecondaryBubble = struct {
    active: bool = false,
    delay_samples: i32 = 0,
    age_seconds: f64 = 0,
    duration_seconds: f64 = 0.1,
    frequency_hz: f64 = 1000,
    phase: f64 = 0,
    gain: f64 = 0,
    pan: f64 = 0,
    jaggedness: f64 = 0,
    filter: StateVariableFilter = .{},
};
parameters: Parameters = .{},
voice: ActiveVoice = .{},
master_envelope: MasterEnvelope = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
fluid_displacement: f64 = 0,
last_disturbance: f64 = 0,
snare_body_filter: StateVariableFilter = .{},
hat_filter: StateVariableFilter = .{},
rock_splash_filter: StateVariableFilter = .{},
disturbance_filter: StateVariableFilter = .{},
wave_filter_l: StateVariableFilter = .{},
wave_filter_r: StateVariableFilter = .{},
water_ir_filter_l: StateVariableFilter = .{},
water_ir_filter_r: StateVariableFilter = .{},
water_filter_l: StateVariableFilter = .{},
water_filter_r: StateVariableFilter = .{},
snare_filters: [24]StateVariableFilter = @splat(.{}),
hat_allpasses: [4]FirstOrderAllpass = @splat(.{}),
secondary_bubbles: [18]SecondaryBubble = @splat(.{}),
cavity_lines: [4][32768]f64 = .{ @splat(0), @splat(0), @splat(0), @splat(0) },
cavity_indices: [4]i32 = @splat(0),
cavity_lengths: [4]i32 = .{ 1499, 2111, 2887, 3571 },
cavity_damp_memory: f64 = 0,
wave_hit_active: bool = false,
wave_hit_age_seconds: f64 = 0,
wave_hit_amount: f64 = 0,
wave_phase: f64 = 0,
whitewash_phase: f64 = 0,
disturbance_phase_a: f64 = 0,
disturbance_phase_b: f64 = 0,
disturbance_drift: f64 = 0,
quad_lfo_phase: f64 = 0,
quad_mirror_l: f64 = 0,
quad_mirror_r: f64 = 0,
left_pink0: f64 = 0,
left_pink1: f64 = 0,
left_pink2: f64 = 0,
right_pink0: f64 = 0,
right_pink1: f64 = 0,
right_pink2: f64 = 0,
hat_phase: f64 = 0,
water_ir_line_l: [4096]f64 = @splat(0),
water_ir_line_r: [4096]f64 = @splat(0),
water_ir_index_l: i32 = 0,
water_ir_index_r: i32 = 0,
output_limiter_l: f64 = 0,
output_limiter_r: f64 = 0,
dc_x_left: f64 = 0,
dc_y_left: f64 = 0,
dc_x_right: f64 = 0,
dc_y_right: f64 = 0,
random: Random = .{ .seed = 0x5741544552544d50 },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.master_envelope.prepare(self.sample_rate);
    self.snare_body_filter.prepare(self.sample_rate);
    self.hat_filter.prepare(self.sample_rate);
    self.rock_splash_filter.prepare(self.sample_rate);
    self.disturbance_filter.prepare(self.sample_rate);
    self.wave_filter_l.prepare(self.sample_rate);
    self.wave_filter_r.prepare(self.sample_rate);
    self.water_ir_filter_l.prepare(self.sample_rate);
    self.water_ir_filter_r.prepare(self.sample_rate);
    self.water_filter_l.prepare(self.sample_rate);
    self.water_filter_r.prepare(self.sample_rate);
    for (&self.snare_filters) |*filter| {
        filter.prepare(self.sample_rate);
    }
    for (&self.secondary_bubbles) |*bubble| {
        bubble.filter.prepare(self.sample_rate);
    }
    self.cavity_lengths = .{ limitInt(32, max_cavity_delay_samples - 1, int(@round(self.sample_rate * 0.031))), limitInt(32, max_cavity_delay_samples - 1, int(@round(self.sample_rate * 0.047))), limitInt(32, max_cavity_delay_samples - 1, int(@round(self.sample_rate * 0.071))), limitInt(32, max_cavity_delay_samples - 1, int(@round(self.sample_rate * 0.113))) };
    self.reset();
}

pub fn reset(self: *Self) void {
    self.voice = .{};
    self.fluid_displacement = 0;
    self.last_disturbance = 0;
    self.master_envelope.reset();
    self.snare_body_filter.reset();
    self.hat_filter.reset();
    self.rock_splash_filter.reset();
    self.disturbance_filter.reset();
    self.wave_filter_l.reset();
    self.wave_filter_r.reset();
    self.water_ir_filter_l.reset();
    self.water_ir_filter_r.reset();
    self.water_filter_l.reset();
    self.water_filter_r.reset();
    for (&self.snare_filters) |*filter| {
        filter.reset();
    }
    for (&self.hat_allpasses) |*allpass| {
        allpass.reset();
    }
    for (&self.secondary_bubbles) |*bubble| {
        bubble.* = .{ .filter = .{} };
        bubble.filter.prepare(self.sample_rate);
    }
    for (&self.cavity_lines) |*line| {
        @memset(line, 0);
    }
    self.cavity_indices = @splat(0);
    self.cavity_damp_memory = 0;
    self.wave_hit_active = false;
    self.wave_hit_age_seconds = 0;
    self.wave_hit_amount = 0;
    self.wave_phase = 0;
    self.whitewash_phase = 0;
    self.disturbance_phase_a = 0;
    self.disturbance_phase_b = 0;
    self.disturbance_drift = 0;
    self.quad_lfo_phase = 0;
    self.quad_mirror_l = 0;
    self.quad_mirror_r = 0;
    self.left_pink0 = 0;
    self.left_pink1 = 0;
    self.left_pink2 = 0;
    self.right_pink0 = 0;
    self.right_pink1 = 0;
    self.right_pink2 = 0;
    self.hat_phase = 0;
    @memset(&self.water_ir_line_l, 0);
    @memset(&self.water_ir_line_r, 0);
    self.water_ir_index_l = 0;
    self.water_ir_index_r = 0;
    self.output_limiter_l = 0;
    self.output_limiter_r = 0;
    self.dc_x_left = 0;
    self.dc_y_left = 0;
    self.dc_x_right = 0;
    self.dc_y_right = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.master_envelope.configure(limit(0.0005, 2, self.parameters.master_attack), limit(0.005, 4, self.parameters.master_decay), self.parameters.master_sustain, limit(0.01, 6, self.parameters.master_release));
}

pub fn trigger(self: *Self, velocity: f64, midi_note_number: i32) void {
    const type_ = self.resolveVoiceType(midi_note_number);
    self.configureVoice(type_, limit(0, 1, velocity));
    self.master_envelope.trigger(0.55 + self.voice.velocity * 0.55);
    const weight: f64 = if (type_ == .kick) 0.66 else if (type_ == .rock) 0.82 else if (type_ == .hand_slap) 0.76 else if (type_ == .wave) 0.7 else if (type_ == .snare) 0.36 else 0.16;
    self.fluid_displacement = limit(0, 2.5, self.fluid_displacement + self.voice.velocity * weight * (0.35 + self.parameters.wake * 0.85));
    if (type_ == .wave or type_ == .kick or type_ == .rock or type_ == .hand_slap) {
        self.wave_hit_active = true;
        self.wave_hit_age_seconds = 0;
        self.wave_hit_amount = limit(0, 1.8, self.wave_hit_amount + self.voice.velocity * weight * (0.42 + self.parameters.wave_depth * 0.78));
    }
    if (type_ == .rock) {
        self.spawnRockSecondaries(self.voice.velocity);
    } else if (type_ == .hand_slap) self.spawnHandSlapSecondaries(self.voice.velocity);
}

pub fn release(self: *Self) void {
    self.master_envelope.release();
}

pub fn next(self: *Self) [2]f64 {
    self.fluid_displacement *= exp(-1 / (self.sample_rate * map01(self.parameters.wake, 0.72, 4.8)));
    self.last_disturbance = self.processLowDisturbance();
    const master = self.processMasterEnvelope();
    const mono_hit = self.processMainVoice();
    const bubbles = self.processSecondaryBubbles();
    const wave = self.processWaveLayer();
    var left: f64 = (mono_hit + bubbles[0] + wave[0]) * master;
    var right: f64 = (mono_hit + bubbles[1] + wave[1]) * master;
    const reflected = self.processQuadLfoReflections(.{ left, right });
    left = self.processWaterIr(reflected[0], &self.water_ir_line_l, &self.water_ir_filter_l, &self.water_ir_index_l);
    right = self.processWaterIr(reflected[1], &self.water_ir_line_r, &self.water_ir_filter_r, &self.water_ir_index_r);
    left = self.processOutputChannel(left, &self.water_filter_l, &self.output_limiter_l, &self.dc_x_left, &self.dc_y_left);
    right = self.processOutputChannel(right, &self.water_filter_r, &self.output_limiter_r, &self.dc_x_right, &self.dc_y_right);
    return .{ limit(-1, 1, left), limit(-1, 1, right) };
}

pub fn isActive(self: *const Self) bool {
    if (self.voice.active or self.master_envelope.isActive() or self.wave_hit_active or self.fluid_displacement > 0.00001) return true;
    for (&self.secondary_bubbles) |*bubble| {
        if (bubble.active) return true;
    }
    return self.wave_filter_l.hasTail() or self.wave_filter_r.hasTail() or self.water_filter_l.hasTail() or self.water_filter_r.hasTail();
}

fn configureVoice(self: *Self, type_: VoiceType, velocity: f64) void {
    const size_macro = normalize(self.parameters.size, 0.1, 45);
    const shape = clamp01(self.parameters.jaggedness);
    self.voice = .{};
    self.voice.type_ = type_;
    self.voice.active = true;
    self.voice.velocity = limit(0.04, 1, velocity);
    self.voice.phase_a = self.random.double() * tau;
    self.voice.phase_b = self.random.double() * tau;
    self.voice.wobble_phase = self.random.double() * tau;
    switch (type_) {
        .kick => {
            self.voice.radius_mm = map01(size_macro, 25, 45);
            self.voice.jaggedness = limit(0.02, 0.38, shape * 0.45 + 0.08);
            const base = minnaertFrequencyHz(self.voice.radius_mm);
            self.voice.start_hz = limit(72, 170, base * 1.38);
            self.voice.end_hz = limit(24, 58, base * 0.36);
            self.voice.duration_seconds = map01(self.parameters.decay, 0.44, 1.8);
        },
        .snare => {
            self.voice.radius_mm = map01(size_macro, 3.5, 8);
            self.voice.jaggedness = limit(0.45, 1, shape * 0.52 + 0.48);
            self.voice.start_hz = map01(size_macro, 185, 245);
            self.voice.end_hz = self.voice.start_hz * 0.82;
            self.voice.duration_seconds = map01(self.parameters.decay, 0.13, 0.74);
        },
        .hat => {
            self.voice.radius_mm = map01(size_macro, 0.2, 0.9);
            self.voice.jaggedness = limit(0.05, 0.62, shape * 0.48 + 0.12);
            self.voice.start_hz = map01(size_macro, 5200, 2200);
            self.voice.end_hz = self.voice.start_hz * 0.68;
            self.voice.duration_seconds = map01(self.parameters.decay, 0.035, 0.34);
        },
        .rock => {
            self.voice.radius_mm = map01(size_macro, 15, 30);
            self.voice.jaggedness = limit(0.18, 1, shape * 0.72 + 0.28);
            const base = minnaertFrequencyHz(self.voice.radius_mm);
            self.voice.start_hz = limit(58, 155, base * 1.02);
            self.voice.end_hz = self.voice.start_hz * (1.12 + self.voice.jaggedness * 0.42);
            self.voice.duration_seconds = map01(self.parameters.decay, 0.36, 2.4);
        },
        .hand_slap => {
            self.voice.radius_mm = map01(size_macro, 18, 42);
            self.voice.jaggedness = limit(0.1, 0.76, shape * 0.48 + 0.2);
            self.voice.start_hz = map01(size_macro, 190, 82);
            self.voice.end_hz = self.voice.start_hz * map01(self.parameters.cavitation, 0.32, 0.58);
            self.voice.duration_seconds = map01(self.parameters.decay, 0.18, 1.35);
        },
        .wave, .midi_map => {
            self.voice.radius_mm = map01(size_macro, 6, 26);
            self.voice.jaggedness = shape;
            self.voice.start_hz = map01(size_macro, 92, 34);
            self.voice.end_hz = self.voice.start_hz * 0.55;
            self.voice.duration_seconds = map01(self.parameters.decay, 0.9, 4.5);
        },
    }
    self.voice.wobble_hz = wobbleFrequencyHz(self.voice.radius_mm);
}

fn resolveVoiceType(self: *const Self, midi_note_number: i32) VoiceType {
    switch (self.parameters.voice_mode) {
        1 => return .kick,
        2 => return .snare,
        3 => return .hat,
        4 => return .rock,
        5 => return .wave,
        6 => return .hand_slap,
        else => {},
    }
    if (midi_note_number == 36 or midi_note_number == 35) return .kick;
    if (midi_note_number == 38 or midi_note_number == 40) return .snare;
    if (midi_note_number == 42 or midi_note_number == 44 or midi_note_number == 46) return .hat;
    if (midi_note_number == 48 or midi_note_number == 47 or midi_note_number == 50) return .rock;
    if (midi_note_number == 49 or midi_note_number == 51) return .hand_slap;
    if (midi_note_number == 52 or midi_note_number == 53 or midi_note_number == 55) return .wave;
    if (midi_note_number < 38) return .kick;
    if (midi_note_number < 42) return .snare;
    if (midi_note_number < 48) return .hat;
    if (midi_note_number < 60) return .rock;
    return .wave;
}

fn spawnRockSecondaries(self: *Self, velocity: f64) void {
    const count = limitInt(2, secondary_bubble_count, 2 + int(@round(self.voice.jaggedness * fl(secondary_bubble_count - 2))));
    for (0..@intCast(count)) |index| {
        const bubble = &self.secondary_bubbles[index];
        bubble.active = true;
        bubble.delay_samples = int(@round(self.random.double() * map01(self.voice.jaggedness, 0.012, 0.125) * self.sample_rate));
        bubble.age_seconds = 0;
        bubble.duration_seconds = map01(self.random.double(), 0.035, 0.24) * map01(self.parameters.decay, 0.65, 1.65);
        const small_rock_bias = normalize(self.voice.radius_mm, 30, 8);
        const high_ping = map01(small_rock_bias, 520, 4800);
        const low_boom = map01(normalize(self.voice.radius_mm, 15, 30), 380, 120);
        bubble.frequency_hz = map01(self.random.double(), low_boom, high_ping) * (1 + self.voice.jaggedness * self.random.double() * 0.65);
        bubble.phase = self.random.double() * tau;
        bubble.gain = velocity * map01(self.voice.jaggedness, 0.018, 0.072) * map01(self.random.double(), 0.55, 1.25);
        bubble.pan = self.random.double() * 2 - 1;
        bubble.jaggedness = self.voice.jaggedness;
        bubble.filter.reset();
    }
    for (@intCast(count)..secondary_bubble_count) |index| {
        self.secondary_bubbles[index].active = false;
    }
}

fn spawnHandSlapSecondaries(self: *Self, velocity: f64) void {
    const count = limitInt(3, secondary_bubble_count, 4 + int(@round(self.parameters.turbulence * 6 + self.voice.jaggedness * 5)));
    const slap_width = normalize(self.voice.radius_mm, 18, 42);
    for (0..@intCast(count)) |index| {
        const bubble = &self.secondary_bubbles[index];
        bubble.active = true;
        bubble.delay_samples = int(@round(self.random.double() * map01(self.parameters.turbulence, 0.006, 0.095) * self.sample_rate));
        bubble.age_seconds = 0;
        bubble.duration_seconds = map01(self.random.double(), 0.045, 0.32) * map01(self.parameters.decay, 0.7, 1.45);
        const low_bloom = map01(slap_width, 260, 90);
        const high_fizz = map01(slap_width, 2300, 820);
        bubble.frequency_hz = map01(self.random.double(), low_bloom, high_fizz) * (1 + self.parameters.turbulence * self.random.double() * 0.28);
        bubble.phase = self.random.double() * tau;
        bubble.gain = velocity * map01(self.parameters.turbulence, 0.012, 0.056) * map01(self.random.double(), 0.45, 1.1);
        bubble.pan = self.random.double() * 2 - 1;
        bubble.jaggedness = limit(0.12, 0.82, self.voice.jaggedness * 0.74 + self.parameters.turbulence * 0.18);
        bubble.filter.reset();
    }
    for (@intCast(count)..secondary_bubble_count) |index| {
        self.secondary_bubbles[index].active = false;
    }
}

fn processMainVoice(self: *Self) f64 {
    if (!self.voice.active) return 0;
    var output: f64 = 0;
    switch (self.voice.type_) {
        .kick => output = self.processKick(),
        .snare => output = self.processSnare(),
        .hat => output = self.processHat(),
        .rock => output = self.processRock(),
        .hand_slap => output = self.processHandSlap(),
        .wave => output = self.processWaveHit(),
        .midi_map => output = self.processKick(),
    }
    self.voice.age_seconds += self.inverse_sample_rate;
    if (self.voice.age_seconds >= self.voice.duration_seconds) {
        self.voice.active = false;
        self.master_envelope.release();
    }
    return output;
}

fn processMasterEnvelope(self: *Self) f64 {
    return self.master_envelope.process();
}

fn processLowDisturbance(self: *Self) f64 {
    const depth = clamp01(self.parameters.turbulence);
    const rate_a = map01(depth, 0.08, 3.8);
    const rate_b = map01(self.parameters.wake, 0.03, 1.4);
    self.disturbance_phase_a = wrapPhase(self.disturbance_phase_a + tau * rate_a * self.inverse_sample_rate);
    self.disturbance_phase_b = wrapPhase(self.disturbance_phase_b + tau * rate_b * self.inverse_sample_rate);
    self.disturbance_drift += (bipolarNoise(&self.random) * 0.12 - self.disturbance_drift) * map01(depth, 0.00008, 0.0018);
    const swell = sin(self.disturbance_phase_a) * 0.58 + sin(self.disturbance_phase_b + sin(self.disturbance_phase_a * 0.37) * 0.9) * 0.32 + self.disturbance_drift;
    const cutoff = map01(depth, 12, 115);
    return self.disturbance_filter.processLowpass(swell, cutoff, 0.22 + depth * 0.22) * depth * (0.45 + self.fluid_displacement * 0.18);
}

fn processKick(self: *Self) f64 {
    const t = self.voice.age_seconds;
    const wobble_depth = self.parameters.wobble * normalize(self.voice.radius_mm, 4, 45) * 0.42;
    self.voice.wobble_phase = wrapPhase(self.voice.wobble_phase + tau * self.voice.wobble_hz * self.inverse_sample_rate);
    const wobble = sin(self.voice.wobble_phase);
    const disturbance = self.last_disturbance;
    const pitch_env = exp(-t / map01(self.parameters.decay, 0.055, 0.23));
    var frequency: f64 = self.voice.end_hz * pow(@max(1.0001, self.voice.start_hz / self.voice.end_hz), pitch_env);
    frequency *= 1 + wobble * wobble_depth * 0.16;
    frequency *= 1 + disturbance * 0.05;
    frequency = limit(18, self.sample_rate * 0.38, frequency);
    self.voice.phase_a = wrapPhase(self.voice.phase_a + tau * frequency * self.inverse_sample_rate);
    const shock_env = exp(-t / map01(self.parameters.cavitation, 0.0014, 0.0065));
    const one_sample_spike: f64 = if (t <= self.inverse_sample_rate) self.voice.velocity * (1.8 + self.parameters.cavitation * 3.4) else 0;
    const shock = tanh((one_sample_spike + bipolarNoise(&self.random) * 0.38) * shock_env * (1 + self.parameters.cavitation * 3.2));
    const body_env = exp(-t / map01(self.parameters.decay, 0.16, 0.74));
    const amplitude_wobble = 1 - @abs(wobble) * wobble_depth * 0.68;
    const body = sin(self.voice.phase_a + wobble * wobble_depth * 0.42) * body_env * amplitude_wobble * (1 + disturbance * 0.18) * self.voice.velocity;
    const cavity = self.processCavity(body + shock * 0.18, map01(self.parameters.decay, 0.52, 0.86), self.parameters.water_depth);
    return shock * 0.22 * self.parameters.cavitation + (body * 0.78 + cavity * 0.46) * (0.88 + self.parameters.cavitation * 0.32);
}

fn processSnare(self: *Self) f64 {
    const t = self.voice.age_seconds;
    const core_env = exp(-t / 0.042);
    const noise_env = exp(-t / map01(self.parameters.decay, 0.055, 0.38));
    const disturbance = self.last_disturbance;
    const wobble_rate = self.voice.wobble_hz * map01(self.parameters.wobble, 0.6, 1.8);
    self.voice.wobble_phase = wrapPhase(self.voice.wobble_phase + tau * wobble_rate * self.inverse_sample_rate);
    const wobble = sin(self.voice.wobble_phase) * self.parameters.wobble * 0.035 + disturbance * 0.028;
    self.voice.phase_a = wrapPhase(self.voice.phase_a + tau * self.voice.start_hz * (1 + wobble) * self.inverse_sample_rate);
    self.voice.phase_b = wrapPhase(self.voice.phase_b + tau * (self.voice.start_hz * 1.335) * (1 - wobble * 0.7) * self.inverse_sample_rate);
    const core = (sin(self.voice.phase_a) * 0.58 + sin(self.voice.phase_b) * 0.42) * core_env * self.voice.velocity;
    const filtered_core = self.snare_body_filter.processBandpass(core, 210 + self.parameters.size * 2.2, 0.22 + self.parameters.cavitation * 0.24);
    const white = bipolarNoise(&self.random);
    var cloud: f64 = 0;
    for (0..snare_filter_count) |index| {
        const scatter = fl(@rem(@as(i32, @intCast(index)) * 37 + 19, 101)) / 100;
        const base = map01(scatter, 820, 3000);
        const rise = 1 - exp(-t / map01(scatter, 0.006, 0.034));
        const cutoff = base * (1 + rise * map01(self.voice.jaggedness, 0.18, 0.95)) * (1 + disturbance * 0.035);
        const q = map01(self.voice.jaggedness, 0.2, 0.68) + scatter * 0.08;
        const band = self.snare_filters[index].processBandpass(white, cutoff, q);
        cloud += band * (0.036 + scatter * 0.017);
    }
    const disturbance_gain = map01(self.parameters.turbulence, 0.82, 1.28);
    const burst = tanh(cloud * map01(self.voice.jaggedness, 1.3, 4.9) * disturbance_gain) * noise_env * self.voice.velocity * map01(self.parameters.turbulence, 0.44, 0.92);
    return filtered_core * 0.72 + burst;
}

fn processHat(self: *Self) f64 {
    const t = self.voice.age_seconds;
    const env = exp(-t / map01(self.parameters.decay, 0.024, 0.18));
    const white = bipolarNoise(&self.random);
    const disturbance = self.last_disturbance;
    self.hat_phase = wrapPhase(self.hat_phase + tau * self.voice.start_hz * (1 + disturbance * 0.018) * self.inverse_sample_rate);
    const metallic: f64 = if (sin(self.hat_phase) > 0) 1 else -1;
    var fizz: f64 = self.hat_filter.processHighpass(white * 0.82 + metallic * 0.18, map01(self.parameters.water_depth, 5200, 3100), 0.18 + self.parameters.cavitation * 0.2);
    self.whitewash_phase = wrapPhase(self.whitewash_phase + tau * map01(self.parameters.wobble, 5, 38) * self.inverse_sample_rate);
    for (0..self.hat_allpasses.len) |index| {
        const phase_offset = fl(index) * 1.37;
        const coefficient = 0.18 + 0.45 * (0.5 + 0.5 * sin(self.whitewash_phase * (1 + fl(index) * 0.31) + phase_offset));
        fizz = self.hat_allpasses[index].process(fizz, coefficient);
    }
    return tanh(fizz * map01(self.parameters.turbulence, 0.9, 2.1)) * env * (1 + @abs(disturbance) * 0.22) * self.voice.velocity * 0.42;
}

fn processRock(self: *Self) f64 {
    const t = self.voice.age_seconds;
    const rise = 1 - exp(-t / map01(self.parameters.cavitation, 0.035, 0.16));
    var frequency: f64 = self.voice.start_hz * pow(@max(1.0001, self.voice.end_hz / self.voice.start_hz), rise);
    const disturbance = self.last_disturbance;
    self.voice.wobble_phase = wrapPhase(self.voice.wobble_phase + tau * self.voice.wobble_hz * self.inverse_sample_rate);
    const wobble = sin(self.voice.wobble_phase);
    frequency *= 1 + wobble * self.parameters.wobble * self.voice.jaggedness * 0.075;
    frequency *= 1 + disturbance * 0.07;
    frequency = limit(18, self.sample_rate * 0.38, frequency);
    self.voice.phase_a = wrapPhase(self.voice.phase_a + tau * frequency * self.inverse_sample_rate);
    const hydro_env = exp(-t / map01(self.parameters.decay, 0.22, 1.1));
    const smooth_body = sin(self.voice.phase_a + wobble * self.parameters.wobble * 0.25) * hydro_env * self.voice.velocity * map01(self.voice.jaggedness, 1.05, 0.64) * (1 + disturbance * 0.18);
    const splash_env = exp(-t / map01(self.voice.jaggedness, 0.012, 0.055));
    const splash = self.rock_splash_filter.processHighpass(bipolarNoise(&self.random), map01(self.parameters.water_depth, 1600, 640), 0.2 + self.voice.jaggedness * 0.22) * splash_env * self.voice.jaggedness * map01(self.parameters.turbulence, 0.34, 0.92);
    const cavity = self.processCavity(smooth_body + splash * 0.12, map01(self.parameters.decay, 0.44, 0.8), self.parameters.water_depth);
    return smooth_body * 0.72 + splash * 0.28 + cavity * 0.38;
}

fn processHandSlap(self: *Self) f64 {
    const t = self.voice.age_seconds;
    const pitch_env = exp(-t / map01(self.parameters.cavitation, 0.025, 0.11));
    var frequency: f64 = self.voice.end_hz * pow(@max(1.0001, self.voice.start_hz / self.voice.end_hz), pitch_env);
    const disturbance = self.last_disturbance;
    self.voice.wobble_phase = wrapPhase(self.voice.wobble_phase + tau * self.voice.wobble_hz * self.inverse_sample_rate);
    const wobble = sin(self.voice.wobble_phase);
    frequency *= 1 + wobble * self.parameters.wobble * 0.035;
    frequency *= 1 + disturbance * 0.08;
    frequency = limit(18, self.sample_rate * 0.38, frequency);
    self.voice.phase_a = wrapPhase(self.voice.phase_a + tau * frequency * self.inverse_sample_rate);
    self.voice.phase_b = wrapPhase(self.voice.phase_b + tau * frequency * 0.52 * self.inverse_sample_rate);
    const slap_env = exp(-t / map01(self.parameters.cavitation, 0.006, 0.028));
    const palm_env = (1 - exp(-t / 0.0035)) * exp(-t / map01(self.parameters.decay, 0.16, 0.88));
    const suction_env = exp(-t / map01(self.parameters.decay, 0.075, 0.42));
    const flat_impulse: f64 = if (t <= self.inverse_sample_rate * 2) self.voice.velocity * (1 + self.parameters.cavitation * 1.4) else 0;
    const sheet_noise = self.rock_splash_filter.processHighpass(bipolarNoise(&self.random) * 0.86 + flat_impulse, map01(self.parameters.water_depth, 1250, 420), 0.13 + self.voice.jaggedness * 0.18);
    const slap = tanh(sheet_noise * map01(self.parameters.cavitation, 1.4, 4.8)) * slap_env * map01(self.parameters.turbulence, 0.48, 1.1) * self.voice.velocity;
    const palm = sin(self.voice.phase_a + wobble * self.parameters.wobble * 0.16) * palm_env * self.voice.velocity * map01(self.voice.jaggedness, 0.92, 0.54) * (1 + disturbance * 0.22);
    const suction = -sin(self.voice.phase_b) * suction_env * self.voice.velocity * self.parameters.cavitation * 0.14;
    const cavity = self.processCavity(palm + slap * 0.07 + suction, map01(self.parameters.decay, 0.38, 0.72), self.parameters.water_depth);
    return palm * 0.52 + slap * 0.46 + suction * 0.18 + cavity * 0.3;
}

fn processWaveHit(self: *Self) f64 {
    const t = self.voice.age_seconds;
    const attack = map01(self.parameters.master_attack / 2, 0.012, 0.18);
    const rise = 1 - exp(-t / attack);
    const decay = exp(-t / map01(self.parameters.decay, 0.55, 3.8));
    const env = rise * decay;
    const disturbance = self.last_disturbance;
    self.voice.phase_a = wrapPhase(self.voice.phase_a + tau * self.voice.start_hz * (1 + disturbance * 0.08) * self.inverse_sample_rate);
    self.voice.phase_b = wrapPhase(self.voice.phase_b + tau * self.voice.start_hz * 0.47 * self.inverse_sample_rate);
    const surge = (sin(self.voice.phase_a) * 0.78 + sin(self.voice.phase_b) * 0.22) * env * self.voice.velocity * 0.36;
    const wash = self.nextPinkLeft(bipolarNoise(&self.random)) * env * map01(self.parameters.wave_depth, 0.08, 0.34) * (1 + @abs(disturbance) * 0.5);
    return surge + wash;
}

fn processSecondaryBubbles(self: *Self) [2]f64 {
    var left: f64 = 0;
    var right: f64 = 0;
    for (&self.secondary_bubbles) |*bubble| {
        if (!bubble.active) continue;
        if (bubble.delay_samples > 0) {
            bubble.delay_samples -= 1;
            continue;
        }
        bubble.age_seconds += self.inverse_sample_rate;
        if (bubble.age_seconds >= bubble.duration_seconds) {
            bubble.active = false;
            continue;
        }
        const env = exp(-bubble.age_seconds / @max(0.001, bubble.duration_seconds * 0.34));
        const sweep = 1 + (1 - env) * bubble.jaggedness * 0.52;
        const frequency = limit(60, self.sample_rate * 0.42, bubble.frequency_hz * sweep);
        bubble.phase = wrapPhase(bubble.phase + tau * frequency * self.inverse_sample_rate);
        const tone = sin(bubble.phase) * map01(bubble.jaggedness, 0.88, 0.32);
        const fizz = bubble.filter.processBandpass(bipolarNoise(&self.random), frequency * (1 + bubble.jaggedness * 0.24), 0.22 + bubble.jaggedness * 0.48);
        const signal = (tone + fizz * bubble.jaggedness * 1.4) * env * bubble.gain;
        left += signal * equalPowerLeft(bubble.pan);
        right += signal * equalPowerRight(bubble.pan);
    }
    return .{ left, right };
}

fn processWaveLayer(self: *Self) [2]f64 {
    if (!self.wave_hit_active) return .{ 0, 0 };
    const rate = limit(0.03, 3, self.parameters.wave_rate);
    self.wave_phase = wrapPhase(self.wave_phase + tau * rate * self.inverse_sample_rate);
    self.wave_hit_age_seconds += self.inverse_sample_rate;
    const alpha: f64 = 0.62;
    const sine_shelf = 0.5 + 0.5 * sin(self.wave_phase);
    const retreat = pow(0.5 + 0.5 * cos(self.wave_phase * 0.5), 4);
    const wave_attack = map01(self.parameters.master_attack / 2, 0.018, 0.26);
    const hit_rise = 1 - exp(-self.wave_hit_age_seconds / wave_attack);
    const hit_decay = exp(-self.wave_hit_age_seconds / map01(self.parameters.decay, 0.55, 5.5));
    const hit_envelope = self.wave_hit_amount * hit_rise * hit_decay;
    if (hit_envelope < 0.00002 and self.wave_hit_age_seconds > 0.04) {
        self.wave_hit_active = false;
        self.wave_hit_amount = 0;
        return .{ 0, 0 };
    }
    var swell: f64 = alpha * sine_shelf + (1 - alpha) * retreat;
    swell = limit(0.02, 1.25, swell + self.fluid_displacement * 0.1 + @abs(self.last_disturbance) * 0.18);
    self.whitewash_phase = wrapPhase(self.whitewash_phase + tau * rate * 4.5 * self.inverse_sample_rate);
    const micro = sin(self.whitewash_phase) * self.parameters.wave_depth * 0.12;
    const white_l = bipolarNoise(&self.random);
    const white_r = bipolarNoise(&self.random);
    const pink_l = self.nextPinkLeft(white_l);
    const pink_r = self.nextPinkRight(white_r);
    var cutoff: f64 = map01(limit(0, 1.35, swell + micro), 90, 1800);
    cutoff *= 1 - self.parameters.water_depth * 0.84;
    cutoff = limit(42, self.sample_rate * 0.42, cutoff);
    const resonance = 0.18 + self.parameters.water_ir * 0.22;
    const filtered_l = self.wave_filter_l.processLowpass(pink_l, cutoff, resonance);
    const filtered_r = self.wave_filter_r.processLowpass(pink_r, cutoff * (0.92 + micro * 0.12), resonance);
    const gain = hit_envelope * map01(self.parameters.wave_depth, 0.04, 0.22) * (0.38 + swell * 0.72);
    return .{ filtered_l * gain, filtered_r * gain * (1 - micro * 0.42) };
}

fn processQuadLfoReflections(self: *Self, input: [2]f64) [2]f64 {
    const wet = clamp01(self.parameters.quad_lfo_wet);
    if (wet <= 0.0001) return input;
    const rate = limit(0.01, 12, self.parameters.quad_lfo_rate);
    self.quad_lfo_phase = wrapPhase(self.quad_lfo_phase + tau * rate * self.inverse_sample_rate);
    const q0 = sin(self.quad_lfo_phase);
    const q1 = sin(self.quad_lfo_phase + pi / 2.0);
    const q2 = -q0;
    const q3 = -q1;
    const mirror = q0 * q1 - q2 * q3;
    self.quad_mirror_l += (input[1] * (0.34 + q1 * 0.13) + input[0] * q2 * 0.08 - self.quad_mirror_l) * 0.018;
    self.quad_mirror_r += (input[0] * (0.34 + q3 * 0.13) + input[1] * q0 * 0.08 - self.quad_mirror_r) * 0.018;
    const wet_l = input[0] * (0.82 + q0 * 0.11) + self.quad_mirror_l * (0.62 + mirror * 0.08) - self.quad_mirror_r * q2 * 0.1;
    const wet_r = input[1] * (0.82 + q2 * 0.11) + self.quad_mirror_r * (0.62 - mirror * 0.08) - self.quad_mirror_l * q0 * 0.1;
    return .{ input[0] + (wet_l - input[0]) * wet, input[1] + (wet_r - input[1]) * wet };
}

fn processCavity(self: *Self, input: f64, feedback: f64, dampening: f64) f64 {
    var sum: f64 = 0;
    var taps: [4]f64 = @splat(0);
    for (0..cavity_line_count) |index| {
        taps[index] = self.cavity_lines[index][@intCast(self.cavity_indices[index])];
        sum += taps[index];
    }
    const mixed_feedback = sum * 0.25 * feedback;
    for (0..cavity_line_count) |index| {
        const next_tap = taps[@intCast(@rem(@as(i32, @intCast(index)) + 1, cavity_line_count))];
        const write = input + mixed_feedback - next_tap * 0.32;
        const write_index = &self.cavity_indices[index];
        self.cavity_lines[index][@intCast(write_index.*)] = limit(-2, 2, write);
        write_index.* += 1;
        if (write_index.* >= self.cavity_lengths[index]) write_index.* = 0;
    }
    const damp_slew = map01(dampening, 0.18, 0.035);
    self.cavity_damp_memory += damp_slew * (sum * 0.25 - self.cavity_damp_memory);
    return self.cavity_damp_memory;
}

fn processWaterIr(self: *Self, input: f64, delay_line: *[4096]f64, filter: *StateVariableFilter, delay_index: *i32) f64 {
    const amount = clamp01(self.parameters.water_ir);
    if (amount <= 0.0001) return input;
    const delay_size = @as(i32, @intCast(delay_line.len));
    const tap_a = @rem(delay_index.* - limitInt(1, delay_size - 1, int(self.sample_rate * 0.0008)) + delay_size, delay_size);
    const tap_b = @rem(delay_index.* - limitInt(1, delay_size - 1, int(self.sample_rate * 0.0021)) + delay_size, delay_size);
    const tap_c = @rem(delay_index.* - limitInt(1, delay_size - 1, int(self.sample_rate * 0.0058)) + delay_size, delay_size);
    const tap_d = @rem(delay_index.* - limitInt(1, delay_size - 1, int(self.sample_rate * 0.013)) + delay_size, delay_size);
    const ir = input * 0.58 + delay_line[@intCast(tap_a)] * 0.22 - delay_line[@intCast(tap_b)] * 0.12 + delay_line[@intCast(tap_c)] * 0.08 + delay_line[@intCast(tap_d)] * 0.045;
    delay_line[@intCast(delay_index.*)] = limit(-2, 2, input + ir * amount * 0.18);
    delay_index.* += 1;
    if (delay_index.* >= delay_size) delay_index.* = 0;
    const cutoff = map01(1 - self.parameters.water_depth, 260, 4200);
    const warm = filter.processLowpass(ir, cutoff, 0.16 + amount * 0.24);
    const resonant = tanh(warm * (1 + amount * 0.75));
    return input + (resonant - input) * amount * 0.72;
}

fn processOutputChannel(self: *Self, input: f64, water_filter: *StateVariableFilter, limiter_envelope: *f64, dc_x: *f64, dc_y: *f64) f64 {
    var signal: f64 = input;
    const absorption_cutoff = map01(1 - self.parameters.water_depth, 780, 11800);
    signal = water_filter.processLowpass(signal, absorption_cutoff, 0.05 + self.parameters.cavitation * 0.08);
    const drive = map01(self.parameters.drive, 1, 9);
    signal = tanh(signal * drive) / tanh(drive);
    const release_value = exp(-1 / (self.sample_rate * 0.038));
    limiter_envelope.* = @max(@abs(signal), limiter_envelope.* * release_value);
    const over = @max(0, limiter_envelope.* - 0.76);
    signal *= 1 / (1 + over * 8);
    const dc_removed = signal - dc_x.* + 0.995 * dc_y.*;
    dc_x.* = signal;
    dc_y.* = dc_removed;
    const gain = pow(clamp01(self.parameters.output_gain), 1.45) * 1.28;
    return dc_removed * gain;
}

fn nextPinkLeft(self: *Self, white: f64) f64 {
    self.left_pink0 = 0.99886 * self.left_pink0 + white * 0.0555179;
    self.left_pink1 = 0.99332 * self.left_pink1 + white * 0.0750759;
    self.left_pink2 = 0.969 * self.left_pink2 + white * 0.153852;
    return (self.left_pink0 + self.left_pink1 + self.left_pink2 + white * 0.5362) * 0.18;
}

fn nextPinkRight(self: *Self, white: f64) f64 {
    self.right_pink0 = 0.99886 * self.right_pink0 + white * 0.0555179;
    self.right_pink1 = 0.99332 * self.right_pink1 + white * 0.0750759;
    self.right_pink2 = 0.969 * self.right_pink2 + white * 0.153852;
    return (self.right_pink0 + self.right_pink1 + self.right_pink2 + white * 0.5362) * 0.18;
}

fn wrapPhase(phase_in: f64) f64 {
    var phase = phase_in;
    if (phase >= tau) {
        phase -= tau * @floor(phase / tau);
    } else if (phase < 0) phase += tau * (1 + @floor(-phase / tau));
    return phase;
}

fn minnaertFrequencyHz(radius_mm: f64) f64 {
    const radius_meters = limit(0.00012, 0.08, radius_mm * 0.001);
    const gamma: f64 = 1.4;
    const pressure: f64 = 101325;
    const density: f64 = 1000;
    const surface_tension: f64 = 0.0728;
    const viscosity: f64 = 0.001;
    const term = 3 * gamma * pressure / density + 4 * surface_tension / (density * radius_meters) - 4 * viscosity * viscosity / (density * density * radius_meters * radius_meters);
    const frequency = 1 / (tau * radius_meters) * @sqrt(@max(1, term));
    return limit(18, 16000, frequency);
}

fn wobbleFrequencyHz(radius_mm: f64) f64 {
    const radius_meters = limit(0.00012, 0.08, radius_mm * 0.001);
    const surface_tension: f64 = 0.0728;
    const density: f64 = 1000;
    const term = 2 * 1 * 4 * surface_tension / (density * pow(radius_meters, 3));
    return limit(2, 60, @sqrt(term) / tau);
}

fn normalize(value: f64, min_value: f64, max_value: f64) f64 {
    if (@abs(max_value - min_value) < 0.0000001) return 0;
    return clamp01((value - min_value) / (max_value - min_value));
}

fn equalPowerLeft(pan: f64) f64 {
    const angle = (limit(-1, 1, pan) + 1) * 0.25 * pi;
    return cos(angle);
}

fn equalPowerRight(pan: f64) f64 {
    const angle = (limit(-1, 1, pan) + 1) * 0.25 * pi;
    return sin(angle);
}
