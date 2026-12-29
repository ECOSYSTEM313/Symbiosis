//! BUTTERFLY SNARE, drums from the sound chips of home computers.
//! Ported from github.com/deastrobooking/BUTTERFLY-SNARE.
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
const lerp = math.lerp;
const clamp01 = math.clamp01;
const midiNoteToFrequency = math.midiNoteToFrequency;
const semitones = math.semitones;
const exp = math.exp;
const sin = math.sin;
const Self = @This();

const num_voice_types = 6;
pub const VoiceType = enum(i32) { kick, snare, tom, hat, clap, zap };

pub const Parameters = struct {
    chip_model: i32 = 0,
    selected_voice: i32 = 0,
    tune_semitones: f64 = 0,
    sweep: f64 = 0.64,
    decay: f64 = 0.48,
    tone: f64 = 0.56,
    pulse: f64 = 0.58,
    noise: f64 = 0.46,
    ring: f64 = 0.28,
    crunch: f64 = 0.38,
    bits: f64 = 0.42,
    rate: f64 = 0.34,
    drive: f64 = 0.36,
    width: f64 = 0.22,
    output_gain: f64 = 0.82,
    voice_levels: [6]f64 = .{ 0.9, 0.82, 0.74, 0.72, 0.68, 0.7 },
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "chip_model", .name = "MODEL", .labels = &.{ "PAL", "NTSC", "Bit I", "Bit II" }, .initial = 0 },
    .{ .field = "selected_voice", .name = "VOICE", .labels = &.{ "Kick", "Snare", "Tom", "Hat", "Clap", "Zap" }, .initial = 1 },
    .{ .field = "tune_semitones", .name = "TUNE", .min = -24, .max = 24, .initial = 0, .per = 1 },
    share("sweep", "SWEEP", 64),
    share("decay", "DECAY", 48),
    share("tone", "TONE", 56),
    share("pulse", "PULSE", 58),
    share("noise", "NOISE", 46),
    share("ring", "RING", 28),
    share("crunch", "CRUNCH", 38),
    share("bits", "BITS", 42),
    share("rate", "RATE", 34),
    share("drive", "DRIVE", 36),
    share("width", "WIDTH", 22),
    .{ .field = "voice_levels", .index = 0, .name = "KICK", .initial = 90, .hidden = true },
    .{ .field = "voice_levels", .index = 1, .name = "SNARE", .initial = 82, .hidden = true },
    .{ .field = "voice_levels", .index = 2, .name = "TOM", .initial = 74, .hidden = true },
    .{ .field = "voice_levels", .index = 3, .name = "HAT", .initial = 72, .hidden = true },
    .{ .field = "voice_levels", .index = 4, .name = "CLAP", .initial = 68, .hidden = true },
    .{ .field = "voice_levels", .index = 5, .name = "ZAP", .initial = 70, .hidden = true },
    share("output_gain", "OUTPUT", 82),
};

const ActiveVoice = struct {
    active: bool = false,
    type_: VoiceType = .kick,
    velocity: f64 = 0,
    amp: f64 = 0,
    noise_amp: f64 = 0,
    pitch: f64 = 0,
    base_frequency: f64 = 80,
    phase_a: f64 = 0,
    phase_b: f64 = 0,
    phase_c: f64 = 0,
    elapsed: f64 = 0,
    held_sample: f64 = 0,
    tone_state: f64 = 0,
    highpass_state: f64 = 0,
    last_input: f64 = 0,
    pan: f64 = 0,
    hold_counter: i32 = 0,
    clap_tap: i32 = 0,
    noise_state: u32 = 0x12345678,
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
voice_cursor: usize = 0,
seed_counter: u32 = 0xB17E5EED,
voices: [24]ActiveVoice = @splat(.{}),

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.reset();
}

pub fn reset(self: *Self) void {
    for (&self.voices) |*voice| {
        voice.* = .{};
    }
    self.voice_cursor = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
}

pub fn trigger(self: *Self, note_number: i32, velocity: f64) void {
    self.initialiseVoice(self.allocateVoice(), self.mapMidiNoteToVoice(note_number), note_number, limit(0, 1, velocity));
}

/// Plays the chosen voice, whatever the note.
pub fn triggerVoice(self: *Self, note_number: i32, velocity: f64) void {
    const chosen = limitInt(0, num_voice_types - 1, self.parameters.selected_voice);
    self.initialiseVoice(self.allocateVoice(), @fromBackingInt(@intCast(chosen)), note_number, limit(0, 1, velocity));
}

pub fn next(self: *Self) [2]f64 {
    var left: f64 = 0;
    var right: f64 = 0;
    for (&self.voices) |*voice| {
        if (!voice.active) continue;
        const signal = self.renderVoice(voice);
        if (!voice.active) continue;
        const pan = limit(-0.85, 0.85, voice.pan * clamp01(self.parameters.width));
        const left_gain = @sqrt(0.5 * (1 - pan));
        const right_gain = @sqrt(0.5 * (1 + pan));
        left += signal * left_gain;
        right += signal * right_gain;
    }
    const gain = self.parameters.output_gain * self.parameters.output_gain * 1.15;
    left = self.postProcess(left) * gain;
    right = self.postProcess(right) * gain;
    return .{ limit(-1, 1, left), limit(-1, 1, right) };
}

pub fn isActive(self: *const Self) bool {
    for (&self.voices) |*voice| {
        if (voice.active) return true;
    }
    return false;
}

fn wrapPhase(phase_in: f64) f64 {
    var phase = phase_in;
    if (phase >= 1) {
        phase -= @floor(phase);
    } else if (phase < 0) phase += @ceil(-phase);
    return phase;
}

fn triangle(phase_in: f64) f64 {
    var phase = phase_in;
    phase = wrapPhase(phase);
    return 1 - 4 * @abs(phase - 0.5);
}

fn saw(phase: f64) f64 {
    return 2 * wrapPhase(phase) - 1;
}

fn pulse(phase: f64, width: f64) f64 {
    return if (wrapPhase(phase) < limit(0.04, 0.96, width)) 1 else -1;
}

fn softFold(value: f64, amount: f64) f64 {
    const drive = 1 + amount * 4.5;
    var folded: f64 = sin(value * drive);
    folded = tanh(folded * (1 + amount * 1.8));
    return folded;
}

fn mapMidiNoteToVoice(self: *const Self, note_number: i32) VoiceType {
    switch (note_number) {
        35, 36 => return .kick,
        37, 38, 40 => return .snare,
        41, 43, 45, 47, 48 => return .tom,
        42, 44, 46 => return .hat,
        39 => return .clap,
        49, 50, 51 => return .zap,
        else => return @as(VoiceType, @fromBackingInt(@intCast(limitInt(0, num_voice_types - 1, self.parameters.selected_voice)))),
    }
}

fn voiceLevel(self: *const Self, type_: VoiceType) f64 {
    return self.parameters.voice_levels[@intCast(@backingInt(type_))];
}

fn allocateVoice(self: *Self) *ActiveVoice {
    const voice = &self.voices[self.voice_cursor];
    self.voice_cursor = (self.voice_cursor +% 1) % self.voices.len;
    return voice;
}

fn initialiseVoice(self: *Self, voice: *ActiveVoice, type_: VoiceType, note_number: i32, velocity: f64) void {
    const tune = semitones(self.parameters.tune_semitones);
    const note_frequency = midiNoteToFrequency(note_number);
    voice.* = .{};
    voice.active = true;
    voice.type_ = type_;
    voice.velocity = limit(0, 1, velocity);
    voice.amp = voice.velocity;
    voice.noise_amp = voice.velocity;
    voice.pitch = 1;
    voice.noise_state = (0xA341316C ^ self.seed_counter) ^ @as(u32, @bitCast(note_number)) *% 2246822519;
    self.seed_counter = self.seed_counter *% 1664525 +% 1013904223;
    switch (type_) {
        .kick => {
            voice.base_frequency = 48 * tune;
            voice.pan = -0.08;
        },
        .snare => {
            voice.base_frequency = 165 * tune;
            voice.pan = 0.1;
        },
        .tom => {
            voice.base_frequency = limit(70, 520, note_frequency * 0.72 * tune);
            voice.pan = -0.2;
        },
        .hat => {
            voice.base_frequency = 6200 * (0.85 + 0.3 * self.modelBrightness());
            voice.pan = 0.3;
        },
        .clap => {
            voice.base_frequency = 1250 * (0.8 + 0.35 * self.modelBrightness());
            voice.pan = -0.32;
        },
        .zap => {
            voice.base_frequency = limit(180, 2500, note_frequency * 2 * tune);
            voice.pan = 0.24;
        },
    }
}

fn renderVoice(self: *Self, voice: *ActiveVoice) f64 {
    var output: f64 = 0;
    switch (voice.type_) {
        .kick => {
            output = self.renderKick(voice);
        },
        .snare => {
            output = self.renderSnare(voice);
        },
        .tom => {
            output = self.renderTom(voice);
        },
        .hat => {
            output = self.renderHat(voice);
        },
        .clap => {
            output = self.renderClap(voice);
        },
        .zap => {
            output = self.renderZap(voice);
        },
    }
    voice.elapsed += self.inverse_sample_rate;
    if (voice.amp < 0.00002 and voice.noise_amp < 0.00002) voice.active = false;
    return output * self.voiceLevel(voice.type_);
}

fn renderKick(self: *Self, voice: *ActiveVoice) f64 {
    const decay_seconds = 0.08 + clamp01(self.parameters.decay) * 0.95;
    const pitch_decay = 0.012 + (1 - clamp01(self.parameters.tone)) * 0.05;
    const amp_coeff = envelopeCoefficient(self.sample_rate, decay_seconds);
    const pitch_coeff = envelopeCoefficient(self.sample_rate, pitch_decay);
    const transient = exp(-voice.elapsed * 760);
    const sweep = 1 + self.parameters.sweep * self.parameters.sweep * 7.5 * voice.pitch;
    const frequency = limit(24, self.sample_rate * 0.18, voice.base_frequency * sweep);
    const pulse_width = 0.12 + 0.76 * clamp01(self.parameters.pulse);
    voice.phase_a = wrapPhase(voice.phase_a + frequency * self.inverse_sample_rate);
    voice.phase_b = wrapPhase(voice.phase_b + frequency * 0.5 * self.inverse_sample_rate);
    const tri = triangle(voice.phase_a);
    const sub = pulse(voice.phase_b, pulse_width);
    const click = self.nextNoise(voice) * transient * (0.15 + self.parameters.noise * 0.65);
    var signal: f64 = (tri * 0.72 + sub * 0.28) * voice.amp + click;
    signal = self.toneFilter(voice, signal, 800 + 5200 * self.parameters.tone * self.parameters.tone);
    signal = self.chipHold(voice, signal);
    signal = self.crush(signal);
    voice.amp *= amp_coeff;
    voice.noise_amp *= envelopeCoefficient(self.sample_rate, 0.018 + self.parameters.noise * 0.08);
    voice.pitch *= pitch_coeff;
    return signal * (0.85 + voice.velocity * 0.35);
}

fn renderSnare(self: *Self, voice: *ActiveVoice) f64 {
    const body_decay = 0.055 + self.parameters.decay * 0.42;
    const noise_decay = 0.04 + self.parameters.decay * 0.55;
    const snap = exp(-voice.elapsed * (550 - self.parameters.noise * 250));
    const bend = 1 + voice.pitch * self.parameters.sweep * 1.2;
    voice.phase_a = wrapPhase(voice.phase_a + voice.base_frequency * bend * self.inverse_sample_rate);
    voice.phase_b = wrapPhase(voice.phase_b + voice.base_frequency * (1.48 + self.parameters.ring * 0.72) * self.inverse_sample_rate);
    const pulse_width = 0.18 + 0.68 * self.parameters.pulse;
    const body = (pulse(voice.phase_a, pulse_width) * 0.42 + triangle(voice.phase_b) * 0.24 + saw(voice.phase_a + voice.phase_b * self.parameters.ring) * 0.14) * voice.amp;
    var noise: f64 = self.nextNoise(voice) * voice.noise_amp * (0.28 + self.parameters.noise * 0.92);
    noise = self.highpass(voice, noise, 900 + self.parameters.tone * 4300);
    var signal: f64 = body + noise + self.nextNoise(voice) * snap * 0.16;
    signal = self.toneFilter(voice, signal, 1200 + self.parameters.tone * 9600);
    signal = self.chipHold(voice, signal);
    signal = self.crush(signal);
    voice.amp *= envelopeCoefficient(self.sample_rate, body_decay);
    voice.noise_amp *= envelopeCoefficient(self.sample_rate, noise_decay);
    voice.pitch *= envelopeCoefficient(self.sample_rate, 0.03 + self.parameters.sweep * 0.06);
    return signal * (0.72 + voice.velocity * 0.42);
}

fn renderTom(self: *Self, voice: *ActiveVoice) f64 {
    const decay_seconds = 0.08 + self.parameters.decay * 0.72;
    const pitch_decay = 0.028 + self.parameters.sweep * 0.08;
    const bend = 1 + voice.pitch * self.parameters.sweep * 3.2;
    const frequency = limit(50, self.sample_rate * 0.2, voice.base_frequency * bend);
    voice.phase_a = wrapPhase(voice.phase_a + frequency * self.inverse_sample_rate);
    voice.phase_b = wrapPhase(voice.phase_b + frequency * (1 + self.parameters.ring * 1.6) * self.inverse_sample_rate);
    const pulse_width = 0.1 + 0.8 * self.parameters.pulse;
    var signal: f64 = triangle(voice.phase_a) * 0.6 + pulse(voice.phase_b, pulse_width) * 0.28 + saw(voice.phase_a + voice.phase_b * 0.5) * self.parameters.ring * 0.14;
    signal *= voice.amp;
    signal += self.nextNoise(voice) * voice.noise_amp * self.parameters.noise * 0.12;
    signal = self.toneFilter(voice, signal, 500 + self.parameters.tone * 7600);
    signal = self.chipHold(voice, signal);
    signal = self.crush(signal);
    voice.amp *= envelopeCoefficient(self.sample_rate, decay_seconds);
    voice.noise_amp *= envelopeCoefficient(self.sample_rate, 0.03 + self.parameters.noise * 0.05);
    voice.pitch *= envelopeCoefficient(self.sample_rate, pitch_decay);
    return signal * (0.74 + voice.velocity * 0.32);
}

fn renderHat(self: *Self, voice: *ActiveVoice) f64 {
    const decay_seconds = 0.018 + self.parameters.decay * 0.2;
    const metal = self.parameters.ring;
    voice.phase_a = wrapPhase(voice.phase_a + voice.base_frequency * self.inverse_sample_rate);
    voice.phase_b = wrapPhase(voice.phase_b + voice.base_frequency * (1.33 + metal * 0.52) * self.inverse_sample_rate);
    voice.phase_c = wrapPhase(voice.phase_c + voice.base_frequency * (1.87 + metal * 0.76) * self.inverse_sample_rate);
    var square_cluster: f64 = pulse(voice.phase_a, 0.5) + pulse(voice.phase_b, 0.5) * 0.72 + pulse(voice.phase_c, 0.5) * 0.55;
    square_cluster *= 0.25 + self.parameters.pulse * 0.32;
    const noise = self.nextNoise(voice) * (0.45 + self.parameters.noise);
    var signal: f64 = (square_cluster + noise) * voice.noise_amp;
    signal = self.highpass(voice, signal, 4200 + self.parameters.tone * 5600);
    signal = self.chipHold(voice, signal);
    signal = self.crush(signal);
    voice.amp *= envelopeCoefficient(self.sample_rate, decay_seconds);
    voice.noise_amp *= envelopeCoefficient(self.sample_rate, decay_seconds);
    return signal * (0.44 + voice.velocity * 0.34);
}

fn renderClap(self: *Self, voice: *ActiveVoice) f64 {
    const spacing = 0.013 - self.parameters.rate * 0.004;
    const tap_time = int(voice.elapsed / @max(0.004, spacing));
    if (tap_time > voice.clap_tap and tap_time < 5) {
        voice.noise_amp = @max(voice.noise_amp, voice.velocity * (1 - fl(tap_time) * 0.1));
        voice.clap_tap = tap_time;
    }
    const tail = exp(-voice.elapsed / (0.08 + self.parameters.decay * 0.38));
    const noise = self.nextNoise(voice) * voice.noise_amp * (0.8 + self.parameters.noise * 0.8);
    const grain = pulse(voice.phase_a, 0.22 + self.parameters.pulse * 0.4) * 0.12 * tail;
    voice.phase_a = wrapPhase(voice.phase_a + voice.base_frequency * (1 + self.parameters.ring * 1.7) * self.inverse_sample_rate);
    var signal: f64 = self.highpass(voice, noise + grain, 650 + self.parameters.tone * 3600);
    signal = self.toneFilter(voice, signal, 2500 + self.parameters.tone * 8500);
    signal = self.chipHold(voice, signal);
    signal = self.crush(signal);
    voice.amp = tail * voice.velocity;
    voice.noise_amp *= envelopeCoefficient(self.sample_rate, 0.018 + self.parameters.decay * 0.045);
    return signal * (0.52 + voice.velocity * 0.3);
}

fn renderZap(self: *Self, voice: *ActiveVoice) f64 {
    const decay_seconds = 0.035 + self.parameters.decay * 0.32;
    const sweep = 1 + voice.pitch * (2 + self.parameters.sweep * 14);
    const frequency = limit(50, self.sample_rate * 0.3, voice.base_frequency * sweep);
    const pulse_width = 0.04 + self.parameters.pulse * 0.76;
    voice.phase_a = wrapPhase(voice.phase_a + frequency * self.inverse_sample_rate);
    voice.phase_b = wrapPhase(voice.phase_b + frequency * (2 + self.parameters.ring * 4) * self.inverse_sample_rate);
    var signal: f64 = saw(voice.phase_a) * 0.48 + pulse(voice.phase_b, pulse_width) * 0.36 + triangle(voice.phase_a + voice.phase_b * self.parameters.ring) * 0.24;
    signal = softFold(signal, self.parameters.ring * 0.8 + self.parameters.drive * 0.35);
    signal *= voice.amp;
    signal += self.nextNoise(voice) * voice.noise_amp * self.parameters.noise * 0.06;
    signal = self.toneFilter(voice, signal, 1400 + self.parameters.tone * 12500);
    signal = self.chipHold(voice, signal);
    signal = self.crush(signal);
    voice.amp *= envelopeCoefficient(self.sample_rate, decay_seconds);
    voice.noise_amp *= envelopeCoefficient(self.sample_rate, 0.015 + self.parameters.noise * 0.08);
    voice.pitch *= envelopeCoefficient(self.sample_rate, 0.02 + self.parameters.sweep * 0.045);
    return signal * (0.54 + voice.velocity * 0.38);
}

fn nextNoise(_: *Self, voice: *ActiveVoice) f64 {
    const bit = (((voice.noise_state >> 0 ^ voice.noise_state >> 1) ^ voice.noise_state >> 21) ^ voice.noise_state >> 31) & 1;
    voice.noise_state = voice.noise_state >> 1 | bit << 31;
    return fl(@as(i32, @bitCast(voice.noise_state & 0xffff)) - 32768) / 32768;
}

fn chipHold(self: *const Self, voice: *ActiveVoice, input: f64) f64 {
    const period = self.holdPeriodSamples();
    if (period <= 1) return input;
    voice.hold_counter -= 1;
    if (voice.hold_counter <= 0) {
        voice.hold_counter = period;
        voice.held_sample = input;
    }
    return voice.held_sample;
}

fn toneFilter(self: *Self, voice: *ActiveVoice, input: f64, cutoff_hz: f64) f64 {
    const cutoff = limit(20, self.sample_rate * 0.45, cutoff_hz * (0.75 + self.modelBrightness() * 0.4));
    const alpha = 1 - exp(-tau * cutoff * self.inverse_sample_rate);
    voice.tone_state += alpha * (input - voice.tone_state);
    return voice.tone_state;
}

fn highpass(self: *Self, voice: *ActiveVoice, input: f64, cutoff_hz: f64) f64 {
    const cutoff = limit(20, self.sample_rate * 0.45, cutoff_hz);
    const alpha = exp(-tau * cutoff * self.inverse_sample_rate);
    const output = alpha * (voice.highpass_state + input - voice.last_input);
    voice.highpass_state = output;
    voice.last_input = input;
    return output;
}

fn crush(self: *const Self, input: f64) f64 {
    const crush_amount = clamp01(self.parameters.crunch);
    const bit_amount = clamp01(self.parameters.bits);
    const bits = lerp(bit_amount, 15, 4);
    const levels = pow(2, @round(bits));
    const quantised = @round(input * levels) / levels;
    const folded = softFold(quantised, self.parameters.crunch * 0.45 + self.modelDirt() * 0.18);
    return lerp(crush_amount, input, folded);
}

fn postProcess(self: *const Self, input: f64) f64 {
    const drive = 1 + self.parameters.drive * 7 + self.modelDirt() * 1.2;
    var output: f64 = tanh(input * drive) / tanh(drive);
    output = softFold(output, self.parameters.drive * 0.2 + self.parameters.crunch * 0.16);
    return output;
}

fn holdPeriodSamples(self: *const Self) i32 {
    const amount = clamp01(self.parameters.rate);
    const model_offset: i32 = if (self.parameters.chip_model == 1) 2 else if (self.parameters.chip_model == 2) 5 else if (self.parameters.chip_model == 3) 8 else 0;
    return 1 + int(@round(amount * amount * 44)) + model_offset;
}

fn modelBrightness(self: *const Self) f64 {
    switch (self.parameters.chip_model) {
        1 => return 0.7,
        2 => return 0.42,
        3 => return 0.88,
        else => return 0.56,
    }
}

fn modelDirt(self: *const Self) f64 {
    switch (self.parameters.chip_model) {
        1 => return 0.22,
        2 => return 0.52,
        3 => return 0.34,
        else => return 0.38,
    }
}

fn envelopeCoefficient(sample_rate: f64, seconds: f64) f64 {
    return exp(-1 / (sample_rate * @max(0.0001, seconds)));
}
