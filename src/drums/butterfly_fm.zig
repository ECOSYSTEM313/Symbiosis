//! BUTTERFLY FM, drums from four-operator FM chips.
//! Ported from github.com/deastrobooking/BUTTERFLY_FM.
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const fl = math.fl;
const int = math.int;
const pow = math.pow;
const tanh = math.tanh;
const clamp01 = math.clamp01;
const semitones = math.semitones;
const exp = math.exp;
const sin = math.sin;
const Self = @This();

const num_voice_types = 6;
pub const VoiceType = enum(i32) { kick, snare, tom, hat, clap, fx };

pub const Parameters = struct {
    chip_model: i32 = 0,
    selected_voice: i32 = 0,
    tune_semitones: f64 = 0,
    sweep: f64 = 0.55,
    decay: f64 = 0.48,
    tone: f64 = 0.58,
    fm: f64 = 0.6,
    noise: f64 = 0.35,
    click: f64 = 0.38,
    metal: f64 = 0.44,
    body: f64 = 0.58,
    feedback: f64 = 0.24,
    bits: f64 = 0.3,
    rate: f64 = 0.22,
    drive: f64 = 0.38,
    width: f64 = 0.18,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "chip_model", .name = "MODEL", .labels = &.{ "Arc 02", "Arc 01", "Arc 07", "Arc 04" }, .initial = 0 },
    .{ .field = "selected_voice", .name = "VOICE", .labels = &.{ "Kick", "Snare", "Tom", "Hat", "Clap", "FX" }, .initial = 0 },
    .{ .field = "tune_semitones", .name = "TUNE", .min = -24, .max = 24, .initial = 0, .per = 1 },
    share("sweep", "SWEEP", 55),
    share("decay", "DECAY", 48),
    share("tone", "TONE", 58),
    share("fm", "FM", 60),
    share("noise", "NOISE", 35),
    share("click", "CLICK", 38),
    share("metal", "METAL", 44),
    share("body", "BODY", 58),
    share("feedback", "FEEDBACK", 24),
    share("bits", "BITS", 30),
    share("rate", "RATE", 22),
    share("drive", "DRIVE", 38),
    share("width", "WIDTH", 18),
    share("output_gain", "OUTPUT", 82),
};

const OperatorParams = struct {
    ratio: f64 = 1,
    detune_cents: f64 = 0,
    level: f64 = 1,
    attack_ms: f64 = 0.1,
    decay_ms: f64 = 80,
    sustain: f64 = 0,
    release_ms: f64 = 20,
    velocity_sensitivity: f64 = 0.5,
};

const PercEnvelope = struct {
    pub const State = enum(i32) { idle, attack, decay, sustain, release };
    sample_rate: f64 = 44100,
    state: State = .idle,
    value: f64 = 0,
    attack_counter: f64 = 0,
    attack_samples: f64 = 1,
    decay_coeff: f64 = 0.999,
    release_coeff: f64 = 0.999,
    sustain: f64 = 0,

    pub fn prepare(self: *PercEnvelope, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.reset();
    }

    fn set(self: *PercEnvelope, attack_ms: f64, decay_ms: f64, sustain_level: f64, release_ms: f64) void {
        self.attack_samples = @max(1, attack_ms * 0.001 * self.sample_rate);
        self.decay_coeff = self.makeDecay(decay_ms);
        self.release_coeff = self.makeDecay(release_ms);
        self.sustain = limit(0, 1, sustain_level);
    }

    pub fn trigger(self: *PercEnvelope) void {
        self.value = 0;
        self.attack_counter = 0;
        self.state = .attack;
    }

    pub fn reset(self: *PercEnvelope) void {
        self.value = 0;
        self.attack_counter = 0;
        self.state = .idle;
    }

    fn process(self: *PercEnvelope) f64 {
        switch (self.state) {
            .idle => {
                self.value = 0;
            },
            .attack => {
                self.attack_counter += 1;
                self.value = self.attack_counter / self.attack_samples;
                if (self.value >= 1) {
                    self.value = 1;
                    self.state = .decay;
                }
            },
            .decay => {
                self.value = self.sustain + (self.value - self.sustain) * self.decay_coeff;
                if (self.value <= self.sustain + 0.0005) {
                    self.value = self.sustain;
                    self.state = if (self.sustain > 0.0001) .sustain else .idle;
                }
            },
            .sustain => {
                self.value = self.sustain;
            },
            .release => {
                self.value *= self.release_coeff;
                if (self.value < 0.0005) {
                    self.value = 0;
                    self.state = .idle;
                }
            },
        }
        return self.value;
    }

    pub fn isActive(self: *const PercEnvelope) bool {
        return self.state != .idle;
    }

    fn makeDecay(self: *const PercEnvelope, ms: f64) f64 {
        const samples = @max(1, ms * 0.001 * self.sample_rate);
        return pow(0.001, 1 / samples);
    }
};

const FMOperator = struct {
    sample_rate: f64 = 44100,
    params: OperatorParams = .{},
    envelope: PercEnvelope = .{},
    frequency: f64 = 440,
    phase: f64 = 0,
    velocity_gain: f64 = 1,

    pub fn prepare(self: *FMOperator, new_sample_rate: f64) void {
        self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 44100;
        self.envelope.prepare(self.sample_rate);
    }

    fn setParams(self: *FMOperator, new_params: OperatorParams) void {
        self.params = new_params;
        self.envelope.set(self.params.attack_ms, self.params.decay_ms, self.params.sustain, self.params.release_ms);
    }

    pub fn trigger(self: *FMOperator, base_frequency_hz: f64, velocity: f64) void {
        const detune_ratio = pow(2, self.params.detune_cents / 1200);
        self.frequency = limit(1, self.sample_rate * 0.45, base_frequency_hz * self.params.ratio * detune_ratio);
        self.velocity_gain = lerp(1, limit(0, 1, velocity), limit(0, 1, self.params.velocity_sensitivity));
        self.phase = 0;
        self.envelope.trigger();
    }

    pub fn reset(self: *FMOperator) void {
        self.phase = 0;
        self.envelope.reset();
    }

    fn process(self: *FMOperator, phase_mod: f64, pitch_scale: f64) f64 {
        if (!self.envelope.isActive()) return 0;
        const amp = self.envelope.process() * self.params.level * self.velocity_gain;
        const output = sin(self.phase + phase_mod) * amp;
        self.phase += tau * limit(0.01, 32, pitch_scale) * self.frequency / self.sample_rate;
        if (self.phase >= tau) self.phase -= tau * @floor(self.phase / tau);
        return output;
    }

    pub fn isActive(self: *const FMOperator) bool {
        return self.envelope.isActive();
    }
};
pub const Algorithm = enum(i32) { four_op_stack, two_stacks, three_to_one, parallel };

const VoicePatch = struct {
    operators: [4]OperatorParams = @splat(.{}),
    algorithm: Algorithm = .four_op_stack,
    type_: VoiceType = .kick,
    base_frequency_hz: f64 = 80,
    pitch_drop: f64 = 0,
    pitch_decay_ms: f64 = 80,
    feedback: f64 = 0,
    noise_level: f64 = 0,
    click_level: f64 = 0,
    metal_level: f64 = 0,
    drive: f64 = 1,
    bit_crush: f64 = 0,
    sample_rate_crush: f64 = 0,
    low_pass_hz: f64 = 16000,
    high_pass_hz: f64 = 20,
    output_level: f64 = 0.8,
    pan: f64 = 0,
    clap_taps: i32 = 0,
    clap_spacing_ms: f64 = 10,
};

const ActiveVoice = struct {
    sample_rate: f64 = 44100,
    inverse_sample_rate: f64 = 1.0 / 44100.0,
    operators: [4]FMOperator = @splat(.{}),
    patch: VoicePatch = .{},
    pitch_envelope: PercEnvelope = .{},
    click_envelope: PercEnvelope = .{},
    noise_envelope: PercEnvelope = .{},
    active: bool = false,
    velocity: f64 = 1,
    elapsed_samples: f64 = 0,
    last_feedback: f64 = 0,
    held_sample: f64 = 0,
    low_state: f64 = 0,
    high_state: f64 = 0,
    last_filter_input: f64 = 0,
    clap_impulse: f64 = 0,
    held_sample_counter: i32 = 0,
    clap_tap: i32 = -1,
    noise_state: u32 = 0xACE1,

    pub fn isActive(self: *const ActiveVoice) bool {
        return self.active;
    }

    fn getPan(self: *const ActiveVoice) f64 {
        return self.patch.pan;
    }

    pub fn prepare(self: *ActiveVoice, new_sample_rate: f64) void {
        self.sample_rate = @max(1000, new_sample_rate);
        self.inverse_sample_rate = 1 / self.sample_rate;
        for (&self.operators) |*op| {
            op.prepare(self.sample_rate);
        }
        self.pitch_envelope.prepare(self.sample_rate);
        self.click_envelope.prepare(self.sample_rate);
        self.noise_envelope.prepare(self.sample_rate);
        self.reset();
    }

    pub fn trigger(self: *ActiveVoice, new_patch: VoicePatch, _: i32, new_velocity: f64, seed: u32) void {
        self.patch = new_patch;
        self.velocity = limit(0, 1, new_velocity);
        self.noise_state = if (seed == 0) 0xACE1 else seed;
        for (0..self.operators.len) |index| {
            self.operators[index].setParams(self.patch.operators[index]);
            self.operators[index].trigger(self.patch.base_frequency_hz, self.velocity);
        }
        self.pitch_envelope.set(0.1, self.patch.pitch_decay_ms, 0, 1);
        self.click_envelope.set(0.1, limit(1, 30, 2.5 + self.patch.click_level * 14), 0, 1);
        self.noise_envelope.set(0.1, limit(3, 1800, self.patch.operators[0].decay_ms * @as(f64, if (self.patch.type_ == .clap) 1.4 else 0.72)), 0, 1);
        self.pitch_envelope.trigger();
        self.click_envelope.trigger();
        self.noise_envelope.trigger();
        self.active = true;
        self.elapsed_samples = 0;
        self.last_feedback = 0;
        self.held_sample = 0;
        self.held_sample_counter = 0;
        self.low_state = 0;
        self.high_state = 0;
        self.last_filter_input = 0;
        self.clap_impulse = 0;
        self.clap_tap = -1;
    }

    pub fn reset(self: *ActiveVoice) void {
        for (&self.operators) |*op| {
            op.reset();
        }
        self.pitch_envelope.reset();
        self.click_envelope.reset();
        self.noise_envelope.reset();
        self.active = false;
        self.elapsed_samples = 0;
        self.last_feedback = 0;
        self.held_sample = 0;
        self.held_sample_counter = 0;
        self.low_state = 0;
        self.high_state = 0;
        self.last_filter_input = 0;
        self.clap_impulse = 0;
        self.clap_tap = -1;
    }

    pub fn next(self: *ActiveVoice) f64 {
        if (!self.active) return 0;
        const pitch_amount = self.pitch_envelope.process();
        const pitch_scale = @max(0.05, 1 + self.patch.pitch_drop * pitch_amount);
        const feedback = self.last_feedback * self.patch.feedback * 8;
        var output: f64 = 0;
        switch (self.patch.algorithm) {
            .four_op_stack => {
                const m4 = self.operators[3].process(feedback, pitch_scale);
                const m3 = self.operators[2].process(m4 * 8, pitch_scale);
                const m2 = self.operators[1].process(m3 * 8, pitch_scale);
                output = self.operators[0].process(m2 * 8, pitch_scale);
            },
            .two_stacks => {
                const m2 = self.operators[1].process(feedback, pitch_scale);
                const c1 = self.operators[0].process(m2 * 8, pitch_scale);
                const m4 = self.operators[3].process(feedback, pitch_scale);
                const c2 = self.operators[2].process(m4 * 8, pitch_scale);
                output = (c1 + c2) * 0.5;
            },
            .three_to_one => {
                const m2 = self.operators[1].process(feedback, pitch_scale);
                const m3 = self.operators[2].process(feedback, pitch_scale);
                const m4 = self.operators[3].process(feedback, pitch_scale);
                output = self.operators[0].process((m2 + m3 + m4) * 5, pitch_scale);
            },
            .parallel => {
                output = (self.operators[0].process(feedback, pitch_scale) + self.operators[1].process(feedback, pitch_scale) + self.operators[2].process(feedback, pitch_scale) + self.operators[3].process(feedback, pitch_scale)) * 0.25;
            },
        }
        const click = self.click_envelope.process() * self.patch.click_level * self.nextMetallicNoise();
        const noise = self.noise_envelope.process() * (self.patch.noise_level * self.nextWhiteNoise() + self.patch.metal_level * 0.65 * self.nextMetallicNoise());
        output += click + noise;
        if (self.patch.clap_taps > 0) {
            const spacing_samples = @max(1, self.patch.clap_spacing_ms * 0.001 * self.sample_rate);
            const current_tap = int(self.elapsed_samples / spacing_samples);
            if (current_tap != self.clap_tap and current_tap < self.patch.clap_taps) {
                self.clap_tap = current_tap;
                self.clap_impulse = @max(self.clap_impulse, self.velocity * (1 - fl(current_tap) * 0.11));
            }
            output += self.clap_impulse * (self.patch.noise_level * 1.1 * self.nextWhiteNoise() + self.patch.metal_level * 0.55 * self.nextMetallicNoise());
            self.clap_impulse *= secondsToCoeff(self.sample_rate, 0.01 + self.patch.clap_spacing_ms * 0.00035);
        }
        output = self.processFilter(output);
        output = self.processLoFi(output);
        self.last_feedback = output;
        self.elapsed_samples += 1;
        if (!self.hasOperatorTail() and !self.pitch_envelope.isActive() and !self.click_envelope.isActive() and !self.noise_envelope.isActive() and @abs(self.low_state) < 0.00002 and @abs(self.high_state) < 0.00002 and self.clap_impulse < 0.00002) self.active = false;
        return output * self.patch.output_level;
    }

    fn nextWhiteNoise(self: *ActiveVoice) f64 {
        const bit = (((self.noise_state >> 0 ^ self.noise_state >> 2) ^ self.noise_state >> 3) ^ self.noise_state >> 5) & 1;
        self.noise_state = self.noise_state >> 1 | bit << 31;
        return if (self.noise_state & 1 != 0) 1 else -1;
    }

    fn nextMetallicNoise(self: *ActiveVoice) f64 {
        const bit = (((self.noise_state >> 0 ^ self.noise_state >> 1) ^ self.noise_state >> 6) ^ self.noise_state >> 15) & 1;
        self.noise_state = self.noise_state >> 1 | bit << 31;
        const a: f64 = if (self.noise_state & 1 != 0) 1 else -1;
        const b: f64 = if (self.noise_state & 8 != 0) 0.5 else -0.5;
        const c: f64 = if (self.noise_state & 128 != 0) 0.25 else -0.25;
        return limit(-1, 1, a + b + c);
    }

    fn processFilter(self: *ActiveVoice, input: f64) f64 {
        var output: f64 = input;
        if (self.patch.high_pass_hz > 25) {
            const cutoff = limit(20, self.sample_rate * 0.45, self.patch.high_pass_hz);
            const alpha = exp(-tau * cutoff * self.inverse_sample_rate);
            output = alpha * (self.high_state + input - self.last_filter_input);
            self.high_state = output;
            self.last_filter_input = input;
        }
        if (self.patch.low_pass_hz < self.sample_rate * 0.45) {
            const cutoff = limit(20, self.sample_rate * 0.45, self.patch.low_pass_hz);
            const alpha = 1 - exp(-tau * cutoff * self.inverse_sample_rate);
            self.low_state += alpha * (output - self.low_state);
            output = self.low_state;
        }
        return output;
    }

    fn processLoFi(self: *ActiveVoice, input: f64) f64 {
        var output: f64 = tanh(input * self.patch.drive);
        if (self.patch.bit_crush > 0.001) {
            const bits = lerp(16, 4, limit(0, 1, self.patch.bit_crush));
            const steps = pow(2, @round(bits));
            output = @round(output * steps) / steps;
        }
        if (self.patch.sample_rate_crush > 0.001) {
            const hold_samples = 1 + int(@round(self.patch.sample_rate_crush * self.patch.sample_rate_crush * 42));
            self.held_sample_counter -= 1;
            if (self.held_sample_counter <= 0) {
                self.held_sample_counter = hold_samples;
                self.held_sample = output;
            }
            output = self.held_sample;
        }
        return output;
    }

    fn hasOperatorTail(self: *const ActiveVoice) bool {
        for (&self.operators) |*op| {
            if (op.isActive()) return true;
        }
        return false;
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
voice_cursor: usize = 0,
seed_counter: u32 = 0xB171F501,
voices: [12]ActiveVoice = @splat(.{}),

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    for (&self.voices) |*voice| {
        voice.prepare(self.sample_rate);
    }
    self.reset();
}

pub fn reset(self: *Self) void {
    for (&self.voices) |*voice| {
        voice.reset();
    }
    self.voice_cursor = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
}

pub fn trigger(self: *Self, note_number: i32, velocity: f64) void {
    const type_ = selectedVoiceFromIndex(self.parameters.selected_voice);
    const voice = self.allocateVoice();
    self.seed_counter = self.seed_counter *% 1664525 +% 1013904223;
    voice.trigger(self.buildPatch(type_, note_number), note_number, limit(0, 1, velocity), self.seed_counter ^ @as(u32, @bitCast(note_number)) *% 2246822519);
}

pub fn next(self: *Self) [2]f64 {
    var left: f64 = 0;
    var right: f64 = 0;
    for (&self.voices) |*voice| {
        if (!voice.isActive()) continue;
        const signal = voice.next();
        if (!voice.isActive()) continue;
        const pan = limit(-0.85, 0.85, voice.getPan() * clamp01(self.parameters.width));
        const left_gain = @sqrt(0.5 * (1 - pan));
        const right_gain = @sqrt(0.5 * (1 + pan));
        left += signal * left_gain;
        right += signal * right_gain;
    }
    const drive = 1 + clamp01(self.parameters.drive) * 0.45;
    const gain = self.parameters.output_gain * self.parameters.output_gain * 1.35;
    left = tanh(left * drive) * gain;
    right = tanh(right * drive) * gain;
    return .{ limit(-1, 1, left), limit(-1, 1, right) };
}

pub fn isActive(self: *const Self) bool {
    for (&self.voices) |*voice| {
        if (voice.isActive()) return true;
    }
    return false;
}

fn selectedVoiceFromIndex(index: i32) VoiceType {
    return @as(VoiceType, @fromBackingInt(@intCast(limitInt(0, num_voice_types - 1, index))));
}

fn buildPatch(self: *const Self, type_: VoiceType, note_number: i32) VoicePatch {
    var patch: VoicePatch = .{};
    patch.type_ = type_;
    switch (type_) {
        .kick => {
            patch.algorithm = .four_op_stack;
            patch.base_frequency_hz = 55;
            patch.pitch_drop = 1.8;
            patch.pitch_decay_ms = 90;
            patch.feedback = 0.15;
            patch.noise_level = 0.02;
            patch.click_level = 0.25;
            patch.metal_level = 0.04;
            patch.drive = 2.2;
            patch.bit_crush = 0.22;
            patch.sample_rate_crush = 0.05;
            patch.low_pass_hz = 5200;
            patch.high_pass_hz = 24;
            patch.output_level = 0.95;
            patch.pan = -0.08;
            patch.operators[0] = .{ .ratio = 1, .detune_cents = 0, .level = 1, .attack_ms = 0.1, .decay_ms = 180, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.4 };
            patch.operators[1] = .{ .ratio = 1, .detune_cents = 3, .level = 0.8, .attack_ms = 0.1, .decay_ms = 70, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.5 };
            patch.operators[2] = .{ .ratio = 2, .detune_cents = -4, .level = 0.5, .attack_ms = 0.1, .decay_ms = 45, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.5 };
            patch.operators[3] = .{ .ratio = 3, .detune_cents = 0, .level = 0.3, .attack_ms = 0.1, .decay_ms = 20, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.5 };
        },
        .snare => {
            patch.algorithm = .two_stacks;
            patch.base_frequency_hz = 170;
            patch.pitch_drop = 0.35;
            patch.pitch_decay_ms = 45;
            patch.feedback = 0.45;
            patch.noise_level = 0.75;
            patch.click_level = 0.35;
            patch.metal_level = 0.32;
            patch.drive = 2.6;
            patch.bit_crush = 0.35;
            patch.sample_rate_crush = 0.15;
            patch.low_pass_hz = 9800;
            patch.high_pass_hz = 180;
            patch.output_level = 0.76;
            patch.pan = 0.1;
            patch.operators[0] = .{ .ratio = 1, .detune_cents = 0, .level = 0.9, .attack_ms = 0.1, .decay_ms = 110, .sustain = 0, .release_ms = 25, .velocity_sensitivity = 0.4 };
            patch.operators[1] = .{ .ratio = 1.47, .detune_cents = 7, .level = 0.85, .attack_ms = 0.1, .decay_ms = 60, .sustain = 0, .release_ms = 25, .velocity_sensitivity = 0.5 };
            patch.operators[2] = .{ .ratio = 2.03, .detune_cents = -9, .level = 0.6, .attack_ms = 0.1, .decay_ms = 95, .sustain = 0, .release_ms = 25, .velocity_sensitivity = 0.5 };
            patch.operators[3] = .{ .ratio = 3.91, .detune_cents = 2, .level = 0.5, .attack_ms = 0.1, .decay_ms = 50, .sustain = 0, .release_ms = 25, .velocity_sensitivity = 0.5 };
        },
        .tom => {
            const note_bend: f64 = if (note_number > 0) semitones((fl(note_number) - 45) * 0.035) else 1;
            patch.algorithm = .four_op_stack;
            patch.base_frequency_hz = 112 * limit(0.72, 1.34, note_bend);
            patch.pitch_drop = 0.72;
            patch.pitch_decay_ms = 130;
            patch.feedback = 0.2;
            patch.noise_level = 0.04;
            patch.click_level = 0.14;
            patch.metal_level = 0.05;
            patch.drive = 1.8;
            patch.bit_crush = 0.2;
            patch.sample_rate_crush = 0.06;
            patch.low_pass_hz = 6200;
            patch.high_pass_hz = 36;
            patch.output_level = 0.82;
            patch.pan = -0.16;
            patch.operators[0] = .{ .ratio = 1, .detune_cents = 0, .level = 1, .attack_ms = 0.1, .decay_ms = 260, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.4 };
            patch.operators[1] = .{ .ratio = 1.5, .detune_cents = 3, .level = 0.5, .attack_ms = 0.1, .decay_ms = 160, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.5 };
            patch.operators[2] = .{ .ratio = 2, .detune_cents = 0, .level = 0.3, .attack_ms = 0.1, .decay_ms = 110, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.5 };
            patch.operators[3] = .{ .ratio = 2.5, .detune_cents = 0, .level = 0.2, .attack_ms = 0.1, .decay_ms = 75, .sustain = 0, .release_ms = 20, .velocity_sensitivity = 0.5 };
        },
        .hat => {
            patch.algorithm = .parallel;
            patch.base_frequency_hz = 760;
            patch.pitch_drop = 0.02;
            patch.pitch_decay_ms = 12;
            patch.feedback = 0.66;
            patch.noise_level = 0.48;
            patch.click_level = 0.46;
            patch.metal_level = 0.72;
            patch.drive = 2;
            patch.bit_crush = 0.45;
            patch.sample_rate_crush = 0.25;
            patch.low_pass_hz = 15000;
            patch.high_pass_hz = 3600;
            patch.output_level = 0.45;
            patch.pan = 0.28;
            patch.operators[0] = .{ .ratio = 3, .detune_cents = 0, .level = 0.6, .attack_ms = 0.1, .decay_ms = 35, .sustain = 0, .release_ms = 5, .velocity_sensitivity = 0.5 };
            patch.operators[1] = .{ .ratio = 4.7, .detune_cents = 5, .level = 0.55, .attack_ms = 0.1, .decay_ms = 30, .sustain = 0, .release_ms = 5, .velocity_sensitivity = 0.5 };
            patch.operators[2] = .{ .ratio = 6.91, .detune_cents = -6, .level = 0.5, .attack_ms = 0.1, .decay_ms = 24, .sustain = 0, .release_ms = 5, .velocity_sensitivity = 0.5 };
            patch.operators[3] = .{ .ratio = 8.13, .detune_cents = 2, .level = 0.45, .attack_ms = 0.1, .decay_ms = 18, .sustain = 0, .release_ms = 5, .velocity_sensitivity = 0.5 };
        },
        .clap => {
            patch.algorithm = .two_stacks;
            patch.base_frequency_hz = 620;
            patch.pitch_drop = 0.08;
            patch.pitch_decay_ms = 28;
            patch.feedback = 0.42;
            patch.noise_level = 0.82;
            patch.click_level = 0.42;
            patch.metal_level = 0.34;
            patch.drive = 2.4;
            patch.bit_crush = 0.38;
            patch.sample_rate_crush = 0.2;
            patch.low_pass_hz = 9200;
            patch.high_pass_hz = 560;
            patch.output_level = 0.64;
            patch.pan = -0.24;
            patch.clap_taps = 4;
            patch.clap_spacing_ms = 11;
            patch.operators[0] = .{ .ratio = 1, .detune_cents = 0, .level = 0.55, .attack_ms = 0.1, .decay_ms = 120, .sustain = 0, .release_ms = 18, .velocity_sensitivity = 0.4 };
            patch.operators[1] = .{ .ratio = 1.72, .detune_cents = 9, .level = 0.46, .attack_ms = 0.1, .decay_ms = 64, .sustain = 0, .release_ms = 12, .velocity_sensitivity = 0.5 };
            patch.operators[2] = .{ .ratio = 2.31, .detune_cents = -5, .level = 0.38, .attack_ms = 0.1, .decay_ms = 140, .sustain = 0, .release_ms = 18, .velocity_sensitivity = 0.5 };
            patch.operators[3] = .{ .ratio = 3.77, .detune_cents = 4, .level = 0.34, .attack_ms = 0.1, .decay_ms = 58, .sustain = 0, .release_ms = 12, .velocity_sensitivity = 0.5 };
        },
        .fx => {
            patch.algorithm = .three_to_one;
            patch.base_frequency_hz = 360;
            patch.pitch_drop = 2.4;
            patch.pitch_decay_ms = 62;
            patch.feedback = 0.62;
            patch.noise_level = 0.22;
            patch.click_level = 0.32;
            patch.metal_level = 0.3;
            patch.drive = 2.7;
            patch.bit_crush = 0.42;
            patch.sample_rate_crush = 0.22;
            patch.low_pass_hz = 14000;
            patch.high_pass_hz = 72;
            patch.output_level = 0.68;
            patch.pan = 0.18;
            patch.operators[0] = .{ .ratio = 1, .detune_cents = 0, .level = 0.82, .attack_ms = 0.1, .decay_ms = 90, .sustain = 0, .release_ms = 8, .velocity_sensitivity = 0.5 };
            patch.operators[1] = .{ .ratio = 2, .detune_cents = 6, .level = 0.62, .attack_ms = 0.1, .decay_ms = 44, .sustain = 0, .release_ms = 8, .velocity_sensitivity = 0.5 };
            patch.operators[2] = .{ .ratio = 3.5, .detune_cents = -8, .level = 0.52, .attack_ms = 0.1, .decay_ms = 55, .sustain = 0, .release_ms = 8, .velocity_sensitivity = 0.5 };
            patch.operators[3] = .{ .ratio = 5, .detune_cents = 3, .level = 0.44, .attack_ms = 0.1, .decay_ms = 30, .sustain = 0, .release_ms = 8, .velocity_sensitivity = 0.5 };
        },
    }
    const tune = semitones(self.parameters.tune_semitones);
    const sweep = clamp01(self.parameters.sweep);
    const decay = clamp01(self.parameters.decay);
    const tone = clamp01(self.parameters.tone);
    const fm = clamp01(self.parameters.fm);
    const noise = clamp01(self.parameters.noise);
    const click = clamp01(self.parameters.click);
    const metal = clamp01(self.parameters.metal);
    const body = clamp01(self.parameters.body);
    const feedback = clamp01(self.parameters.feedback);
    const bits = clamp01(self.parameters.bits);
    const rate = clamp01(self.parameters.rate);
    const drive = clamp01(self.parameters.drive);
    const brightness = self.modelBrightness();
    const dirt = self.modelDirt();
    patch.base_frequency_hz *= tune;
    patch.pitch_drop *= lerp(0.35, 1.85, sweep);
    patch.pitch_decay_ms *= lerp(0.65, 1.35, 1 - sweep * 0.35);
    patch.feedback = limit(0, 0.98, patch.feedback * lerp(0.45, 2.2, feedback) + fm * 0.05);
    patch.noise_level *= lerp(0.18, 1.85, noise);
    patch.click_level *= lerp(0.15, 1.8, click);
    patch.metal_level *= lerp(0.2, 1.75, metal);
    patch.drive = @max(0.5, patch.drive * lerp(0.65, 1.85, drive) + dirt * 0.45);
    patch.bit_crush = clamp01(patch.bit_crush + bits * 0.62 + dirt * 0.1);
    patch.sample_rate_crush = clamp01(patch.sample_rate_crush + rate * 0.65 + self.modelClockDrag());
    patch.output_level *= lerp(0.72, 1.18, body);
    const target_low_pass = lerp(900, self.sample_rate * 0.42, tone * tone) * lerp(0.84, 1.22, brightness);
    patch.low_pass_hz = limit(600, self.sample_rate * 0.45, @min(patch.low_pass_hz * lerp(0.72, 1.35, tone), target_low_pass));
    if (type_ == .hat) {
        patch.high_pass_hz *= lerp(0.75, 1.35, tone);
    } else if (type_ == .clap) patch.high_pass_hz *= lerp(0.85, 1.2, tone);
    patch.clap_spacing_ms = limit(5, 16, patch.clap_spacing_ms - rate * 5.5 + metal * 1.5);
    for (0..patch.operators.len) |index| {
        const op = &patch.operators[index];
        if (@as(i32, @intCast(index)) == 0) {
            op.level *= lerp(0.62, 1.42, body);
        } else {
            op.level *= lerp(0.35, 1.72, fm);
        }
        op.decay_ms *= if (type_ == .hat) lerp(0.35, 6, decay * decay) else lerp(0.38, 2.55, decay);
        op.release_ms *= lerp(0.6, 2.2, decay);
        op.detune_cents += (brightness - 0.62) * 5 + dirt * @as(f64, if (@as(i32, @intCast(index)) == 0) 0 else 6);
    }
    if (self.parameters.chip_model == 2) {
        patch.operators[3].level *= 0.55;
        patch.feedback *= 0.86;
    } else if (self.parameters.chip_model == 3) {
        patch.noise_level *= 1.18;
        patch.metal_level *= 1.12;
    }
    return patch;
}

fn allocateVoice(self: *Self) *ActiveVoice {
    const voice = &self.voices[self.voice_cursor];
    self.voice_cursor = (self.voice_cursor +% 1) % self.voices.len;
    return voice;
}

fn modelBrightness(self: *const Self) f64 {
    switch (self.parameters.chip_model) {
        1 => return 0.86,
        2 => return 0.52,
        3 => return 0.74,
        else => return 0.68,
    }
}

fn modelDirt(self: *const Self) f64 {
    switch (self.parameters.chip_model) {
        1 => return 0.18,
        2 => return 0.44,
        3 => return 0.58,
        else => return 0.28,
    }
}

fn modelClockDrag(self: *const Self) f64 {
    switch (self.parameters.chip_model) {
        1 => return 0.02,
        2 => return 0.05,
        3 => return 0.09,
        else => return 0,
    }
}

fn lerp(a: f64, b: f64, amount: f64) f64 {
    return a + (b - a) * amount;
}

fn secondsToCoeff(sample_rate: f64, seconds: f64) f64 {
    return exp(-1 / (sample_rate * @max(0.00001, seconds)));
}
