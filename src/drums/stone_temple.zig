//! Stone Temple, struck stones that ring in up to eight modes.
//! Ported from github.com/deastrobooking/STONE_TEMPLE.
const math = @import("math.zig");
const Control = @import("control.zig");
const share = Control.share;
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const maxInt = math.maxInt;
const minInt = math.minInt;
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
const Self = @This();

const silence_threshold = 0.0000008;
const max_modes = 8;
const voice_count = 10;
const max_space_delay_samples = 32768;

pub const Parameters = struct {
    stone_mode: i32 = 0,
    morph: f64 = 0,
    size: f64 = 0.52,
    strike_position: f64 = 0.36,
    hardness: f64 = 0.62,
    decay: f64 = 0.58,
    brightness: f64 = 0.56,
    shimmer: f64 = 0.32,
    transient_level: f64 = 0.72,
    body_level: f64 = 0.86,
    coupling: f64 = 0.22,
    pitch_glide: f64 = 0.32,
    space: f64 = 0.34,
    drive: f64 = 0.24,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "stone_mode", .name = "STONE", .labels = &.{ "MIDI Map", "Granite", "Slate", "Quartz", "Obsidian", "Morph" }, .initial = 0 },
    share("morph", "MORPH", 0),
    share("size", "SIZE", 52),
    share("strike_position", "POSITION", 36),
    share("hardness", "HARDNESS", 62),
    share("decay", "DECAY", 58),
    share("brightness", "BRIGHT", 56),
    share("shimmer", "SHIMMER", 32),
    share("transient_level", "STRIKE", 72),
    share("body_level", "BODY", 86),
    share("coupling", "COUPLING", 22),
    share("pitch_glide", "GLIDE", 32),
    share("space", "SPACE", 34),
    share("drive", "DRIVE", 24),
    share("output_gain", "OUTPUT", 82),
};

const ModalFrame = struct {
    frequency_hz: [8]f64 = @splat(0),
    q: [8]f64 = @splat(0),
    amplitude: [8]f64 = @splat(0),
    mode_count: i32 = 0,
    noise_color: f64 = 0.4,
    brightness: f64 = 0.5,
};

const MaterialPreset = struct {
    name: []const u8 = "",
    fundamental_hz: f64 = 120,
    ratios: [8]f64 = @splat(0),
    q: [8]f64 = @splat(0),
    amplitude: [8]f64 = @splat(0),
    mode_count: i32 = 0,
    noise_color: f64 = 0.4,
    brightness: f64 = 0.5,
};

const ModalResonator = struct {
    base_frequency_hz: f64 = 120,
    quality: f64 = 100,
    amplitude: f64 = 0,
    pan: f64 = 0.5,
    z1: f64 = 0,
    z2: f64 = 0,
    last_output: f64 = 0,

    fn getPan(self: *const ModalResonator) f64 {
        return self.pan;
    }

    fn getLastOutput(self: *const ModalResonator) f64 {
        return self.last_output;
    }

    pub fn reset(self: *ModalResonator) void {
        self.z1 = 0;
        self.z2 = 0;
        self.last_output = 0;
    }

    fn configure(self: *ModalResonator, new_frequency_hz: f64, new_q: f64, new_amplitude: f64, new_pan: f64) void {
        self.base_frequency_hz = @max(8, new_frequency_hz);
        self.quality = limit(5, 12000, new_q);
        self.amplitude = limit(0, 4, new_amplitude);
        self.pan = limit(0.02, 0.98, new_pan);
        self.reset();
    }

    fn strike(self: *ModalResonator, amount: f64) void {
        self.z1 += amount;
        self.z2 += amount * 0.18;
    }

    fn process(self: *ModalResonator, excitation: f64, frequency_scale: f64, fm_cents: f64, sr: f64, inv_sr: f64) f64 {
        const frequency = limit(10, sr * 0.465, self.base_frequency_hz * frequency_scale * centsToRatio(fm_cents));
        const radius = exp(-pi * frequency / (self.quality * sr));
        const theta = tau * frequency * inv_sr;
        const feedback = 2 * radius * cos(theta);
        const radius_squared = radius * radius;
        const injected_energy = excitation * @sqrt(@max(0, 1 - radius_squared)) * 0.42;
        const state = limit(-16, 16, injected_energy + feedback * self.z1 - radius_squared * self.z2);
        self.z2 = self.z1;
        self.z1 = state;
        self.last_output = state * self.amplitude;
        return self.last_output;
    }

    fn hasTail(self: *const ModalResonator) bool {
        return @abs(self.z1) > silence_threshold or @abs(self.z2) > silence_threshold;
    }
};

const Voice = struct {
    active: bool = false,
    material_index: i32 = 0,
    mode_count: i32 = 0,
    velocity: f64 = 0,
    age_seconds: f64 = 0,
    max_age_seconds: f64 = 6,
    strike_position: f64 = 0.5,
    hardness: f64 = 0.5,
    brightness: f64 = 0.5,
    noise_color: f64 = 0.5,
    pan: f64 = 0.5,
    noise_low: f64 = 0,
    noise_band: f64 = 0,
    noise_tilt: f64 = 0,
    last_noise: f64 = 0,
    noise_samples_remaining: i32 = 0,
    noise_total_samples: i32 = 1,
    modes: [8]ModalResonator = @splat(.{}),
    last_mode_samples: [8]f64 = @splat(0),
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
voices: [10]Voice = @splat(.{}),
random: Random = .{ .seed = 0x53544f4e45544d50 },
space_line_l: [32768]f64 = @splat(0),
space_line_r: [32768]f64 = @splat(0),
space_index_l: i32 = 0,
space_index_r: i32 = 0,
space_length_l: i32 = 1499,
space_length_r: i32 = 2111,
space_damp_l: f64 = 0,
space_damp_r: f64 = 0,
limiter_envelope_l: f64 = 0,
limiter_envelope_r: f64 = 0,
dc_x_left: f64 = 0,
dc_y_left: f64 = 0,
dc_x_right: f64 = 0,
dc_y_right: f64 = 0,

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.space_length_l = limitInt(32, max_space_delay_samples - 1, int(@round(self.sample_rate * 0.031)));
    self.space_length_r = limitInt(32, max_space_delay_samples - 1, int(@round(self.sample_rate * 0.043)));
    self.reset();
}

pub fn reset(self: *Self) void {
    for (&self.voices) |*voice| {
        voice.* = .{};
    }
    @memset(&self.space_line_l, 0);
    @memset(&self.space_line_r, 0);
    self.space_index_l = 0;
    self.space_index_r = 0;
    self.space_damp_l = 0;
    self.space_damp_r = 0;
    self.limiter_envelope_l = 0;
    self.limiter_envelope_r = 0;
    self.dc_x_left = 0;
    self.dc_y_left = 0;
    self.dc_x_right = 0;
    self.dc_y_right = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
}

pub fn trigger(self: *Self, velocity: f64, midi_note_number: i32) void {
    const voice = &self.voices[@intCast(self.findVoiceToSteal())];
    self.configureVoice(voice, velocity, midi_note_number);
}

pub fn next(self: *Self) [2]f64 {
    var output: [2]f64 = @splat(0);
    for (&self.voices) |*voice| {
        const rendered = self.renderVoice(voice);
        output[0] += rendered[0];
        output[1] += rendered[1];
    }
    output = self.processSpace(output);
    output = self.processOutput(output);
    return .{ limit(-1, 1, output[0]), limit(-1, 1, output[1]) };
}

pub fn isActive(self: *const Self) bool {
    for (&self.voices) |*voice| {
        if (voice.active) return true;
    }
    return @abs(self.space_damp_l) > silence_threshold or @abs(self.space_damp_r) > silence_threshold or self.limiter_envelope_l > silence_threshold or self.limiter_envelope_r > silence_threshold;
}

fn configureVoice(self: *Self, voice: *Voice, velocity: f64, midi_note_number: i32) void {
    voice.* = .{};
    voice.active = true;
    voice.velocity = limit(0, 1, velocity);
    const selected_mode = self.parameters.stone_mode;
    voice.material_index = if (selected_mode == 0 or selected_mode == 5) self.materialForMidiNote(midi_note_number) else limitInt(0, 3, selected_mode - 1);
    const pitch_scale = self.noteScaleForTrigger(voice.material_index, midi_note_number) * pow(2, map01(self.parameters.size, 1.15, -1.15));
    const frame = if (selected_mode == 5) self.morphedFrame(self.parameters.morph, pitch_scale) else self.frameForMaterial(voice.material_index, pitch_scale);
    voice.mode_count = frame.mode_count;
    voice.strike_position = limit(0.04, 0.96, self.parameters.strike_position);
    voice.hardness = clamp01(self.parameters.hardness);
    voice.brightness = limit(0, 1, 0.65 * clamp01(self.parameters.brightness) + 0.35 * frame.brightness);
    voice.noise_color = limit(0, 1, 0.66 * frame.noise_color + 0.22 * voice.hardness + 0.12 * self.parameters.brightness);
    voice.pan = limit(0.08, 0.92, 0.5 + sin(fl(midi_note_number) * 0.47) * 0.16);
    const impact_ms = map01(voice.hardness, 2.4, 17);
    voice.noise_total_samples = maxInt(1, int(@round(self.sample_rate * impact_ms * 0.001)));
    voice.noise_samples_remaining = voice.noise_total_samples;
    const decay_scale = interpolateGeometric(0.38, 2.85, clamp01(self.parameters.decay));
    voice.max_age_seconds = limit(0.35, 14, 1.4 + decay_scale * (1.25 + frame.q[0] / 100));
    for (0..@intCast(voice.mode_count)) |mode| {
        const ratio = frame.frequency_hz[mode] / @max(20, frame.frequency_hz[0]);
        const position = voice.strike_position;
        const mode_number = fl(@as(i32, @intCast(mode)) + 1);
        const x_shape = 0.16 + 0.84 * @abs(sin(pi * mode_number * (0.035 + 0.93 * position)));
        const y_shape = 0.68 + 0.32 * @abs(sin(pi * (mode_number * 0.71 + 0.18) * (0.22 + 0.58 * (1 - position))));
        const hardness_tilt = pow(limit(1, 40, ratio), map01(voice.hardness, -0.42, 0.58));
        const brightness_tilt = pow(limit(1, 40, ratio), map01(voice.brightness, -0.2, 0.36));
        const amp = frame.amplitude[mode] * x_shape * y_shape * limit(0.16, 2.2, hardness_tilt * brightness_tilt) * map01(self.parameters.body_level, 0, 1.45);
        const q = frame.q[mode] * decay_scale * (0.78 + voice.hardness * 0.22);
        const pan = limit(0.04, 0.96, 0.5 + sin(mode_number * 1.72 + position * 4.8) * (0.12 + self.parameters.shimmer * 0.32));
        voice.modes[mode].configure(frame.frequency_hz[mode], q, amp, pan);
        voice.modes[mode].strike(voice.velocity * (0.28 + 0.72 * voice.hardness) * (0.88 + 0.18 * @as(f64, if (@as(i32, @intCast(mode)) == 0) 1 else 0)));
    }
}

fn renderVoice(self: *Self, voice: *Voice) [2]f64 {
    if (!voice.active) return @splat(0);
    voice.age_seconds += self.inverse_sample_rate;
    var excitation: f64 = 0;
    if (voice.noise_samples_remaining > 0) {
        const white = bipolarNoise(&self.random);
        const color = limit(0, 1, voice.noise_color);
        const low_alpha = 1 - exp(-tau * map01(voice.brightness, 450, 6800) * self.inverse_sample_rate);
        const band_alpha = 1 - exp(-tau * map01(voice.hardness, 1400, 12000) * self.inverse_sample_rate);
        voice.noise_low += (white - voice.noise_low) * low_alpha;
        const high = white - voice.noise_low;
        voice.noise_band += (high - voice.noise_band) * band_alpha;
        voice.noise_tilt += (white - voice.noise_tilt) * 0.018;
        const low_layer = voice.noise_low;
        const band_layer = voice.noise_band;
        const high_layer = high - voice.noise_tilt * 0.25;
        const dark_to_band = low_layer * (1 - color) + band_layer * color;
        const colored = dark_to_band * (1 - smootherStep(color)) + high_layer * smootherStep(color);
        const progress = fl(voice.noise_samples_remaining) / fl(voice.noise_total_samples);
        const envelope = progress * progress * (0.25 + voice.hardness * 0.75);
        const click: f64 = if (voice.noise_samples_remaining == voice.noise_total_samples) 1 + voice.hardness * 1.6 else 0;
        excitation = (colored * envelope + click) * voice.velocity * map01(self.parameters.transient_level, 0, 1.35);
        voice.noise_samples_remaining -= 1;
    }
    const coupling_bus = couplingOf(voice.*);
    const glide_depth = clamp01(self.parameters.pitch_glide) * (0.003 + voice.hardness * 0.0075);
    const glide_time = map01(self.parameters.pitch_glide, 0.006, 0.032);
    const glide_scale = 1 + glide_depth * exp(-voice.age_seconds / glide_time);
    const coupling_amount = clamp01(self.parameters.coupling) * clamp01(self.parameters.shimmer);
    var output: [2]f64 = @splat(0);
    var tail_energy: f64 = 0;
    for (0..@intCast(voice.mode_count)) |mode| {
        const mode_sign: f64 = if (@as(i32, @intCast(mode)) & 1 == 0) 1 else -1;
        const fm_cents = limit(-18, 18, coupling_bus * mode_sign * coupling_amount * map01(voice.hardness, 3, 16));
        const sample = voice.modes[mode].process(excitation, glide_scale, fm_cents, self.sample_rate, self.inverse_sample_rate);
        const panned = limit(0.02, 0.98, voice.modes[mode].getPan() * 0.72 + voice.pan * 0.28);
        output[0] += sample * equalPowerLeft(panned);
        output[1] += sample * equalPowerRight(panned);
        voice.last_mode_samples[mode] = sample;
        tail_energy += @abs(sample);
    }
    const trim = 0.24 + self.parameters.body_level * 0.16;
    output[0] *= trim;
    output[1] *= trim;
    if (voice.age_seconds > voice.max_age_seconds or voice.noise_samples_remaining <= 0 and voice.age_seconds > 0.05 and tail_energy < silence_threshold) {
        var has_any_tail: bool = false;
        for (0..@intCast(voice.mode_count)) |mode| {
            has_any_tail = has_any_tail or voice.modes[mode].hasTail();
        }
        if (!has_any_tail or voice.age_seconds > voice.max_age_seconds) voice.active = false;
    }
    return output;
}

fn processSpace(self: *Self, input: [2]f64) [2]f64 {
    const wet = clamp01(self.parameters.space);
    const feedback = 0.18 + wet * 0.46;
    const damp = 0.18 + wet * 0.22;
    const read_l = self.space_line_l[@intCast(self.space_index_l)];
    const read_r = self.space_line_r[@intCast(self.space_index_r)];
    self.space_damp_l += (read_l - self.space_damp_l) * damp;
    self.space_damp_r += (read_r - self.space_damp_r) * damp;
    self.space_line_l[@intCast(self.space_index_l)] = limit(-4, 4, input[0] + self.space_damp_r * feedback);
    self.space_line_r[@intCast(self.space_index_r)] = limit(-4, 4, input[1] + self.space_damp_l * feedback);
    self.space_index_l += 1;
    if (self.space_index_l >= self.space_length_l) self.space_index_l = 0;
    self.space_index_r += 1;
    if (self.space_index_r >= self.space_length_r) self.space_index_r = 0;
    return .{ input[0] * (1 - wet * 0.28) + self.space_damp_r * wet * 0.38, input[1] * (1 - wet * 0.28) + self.space_damp_l * wet * 0.38 };
}

fn processOutput(self: *Self, input: [2]f64) [2]f64 {
    const drive = clamp01(self.parameters.drive);
    const gain = 1 + drive * 7.5;
    const out_gain = map01(self.parameters.output_gain, 0, 1.35) / (1 + drive * 0.55);
    var left: f64 = tanh(input[0] * gain) * out_gain;
    var right: f64 = tanh(input[1] * gain) * out_gain;
    left = processLimiter(left, &self.limiter_envelope_l);
    right = processLimiter(right, &self.limiter_envelope_r);
    left = removeDc(left, &self.dc_x_left, &self.dc_y_left);
    right = removeDc(right, &self.dc_x_right, &self.dc_y_right);
    return .{ left, right };
}

fn findVoiceToSteal(self: *const Self) i32 {
    var oldest: i32 = 0;
    var oldest_age: f64 = -1;
    for (0..voice_count) |index| {
        const voice = &self.voices[index];
        if (!voice.active) return @as(i32, @intCast(index));
        if (voice.age_seconds > oldest_age) {
            oldest_age = voice.age_seconds;
            oldest = @as(i32, @intCast(index));
        }
    }
    return oldest;
}

fn frameForMaterial(_: *const Self, material_index: i32, pitch_scale: f64) ModalFrame {
    const source = preset(material_index);
    var frame: ModalFrame = .{};
    frame.mode_count = source.mode_count;
    frame.noise_color = source.noise_color;
    frame.brightness = source.brightness;
    for (0..@intCast(source.mode_count)) |mode| {
        frame.frequency_hz[mode] = source.fundamental_hz * source.ratios[mode] * pitch_scale;
        frame.q[mode] = source.q[mode];
        frame.amplitude[mode] = source.amplitude[mode];
    }
    return frame;
}

fn morphedFrame(_: *const Self, position: f64, pitch_scale: f64) ModalFrame {
    const scaled = clamp01(position) * 3;
    const lower = limitInt(0, 3, int(@floor(scaled)));
    const upper = limitInt(0, 3, lower + 1);
    const amount = scaled - fl(lower);
    const a = preset(lower);
    const b = preset(upper);
    var frame: ModalFrame = .{};
    frame.mode_count = minInt(a.mode_count, b.mode_count);
    frame.noise_color = a.noise_color + (b.noise_color - a.noise_color) * amount;
    frame.brightness = a.brightness + (b.brightness - a.brightness) * amount;
    for (0..@intCast(frame.mode_count)) |mode| {
        const frequency_a = a.fundamental_hz * a.ratios[mode];
        const frequency_b = b.fundamental_hz * b.ratios[mode];
        frame.frequency_hz[mode] = interpolateGeometric(frequency_a, frequency_b, amount) * pitch_scale;
        frame.q[mode] = interpolateGeometric(a.q[mode], b.q[mode], amount);
        frame.amplitude[mode] = a.amplitude[mode] + (b.amplitude[mode] - a.amplitude[mode]) * amount;
    }
    return frame;
}

fn materialForMidiNote(_: *const Self, midi_note_number: i32) i32 {
    if (midi_note_number <= 37) return 0;
    if (midi_note_number == 38 or midi_note_number == 39 or midi_note_number == 40) return 1;
    if (midi_note_number == 42 or midi_note_number == 44 or midi_note_number == 46 or midi_note_number == 47) return 2;
    return 3;
}

fn noteScaleForTrigger(self: *const Self, material_index: i32, midi_note_number: i32) f64 {
    const selected_mode = self.parameters.stone_mode;
    if (selected_mode != 0) return pow(2, limit(-36, 36, fl(midi_note_number - 60)) / 12);
    const anchors: [4]i32 = .{ 36, 38, 42, 48 };
    const anchor = anchors[@intCast(limitInt(0, 3, material_index))];
    return pow(2, limit(-24, 24, fl(midi_note_number - anchor)) / 24);
}

fn preset(material_index: i32) *const MaterialPreset {
    const material_presets: [4]MaterialPreset = .{ .{ .name = "Granite", .fundamental_hz = 120, .ratios = .{ 1, 2.756, 5.405, 8.933, 13.34, 18.64, 24.84, 31.96 }, .q = .{ 80, 120, 190, 280, 360, 430, 520, 620 }, .amplitude = .{ 1, 0.42, 0.21, 0.12, 0.07, 0.045, 0.03, 0.02 }, .mode_count = 8, .noise_color = 0.16, .brightness = 0.26 }, .{ .name = "Slate", .fundamental_hz = 320, .ratios = .{ 1, 2.31, 4.78, 7.93, 12.6, 17.9, 25.1, 33.3 }, .q = .{ 60, 90, 150, 220, 310, 390, 480, 570 }, .amplitude = .{ 0.92, 0.56, 0.26, 0.15, 0.085, 0.052, 0.032, 0.022 }, .mode_count = 8, .noise_color = 0.48, .brightness = 0.44 }, .{ .name = "Quartz", .fundamental_hz = 680, .ratios = .{ 1, 2.68, 5.45, 9.21, 14.8, 21.6, 30.2, 39.7 }, .q = .{ 420, 780, 1180, 1500, 1760, 2050, 2380, 2700 }, .amplitude = .{ 0.7, 0.54, 0.35, 0.21, 0.135, 0.085, 0.055, 0.038 }, .mode_count = 8, .noise_color = 0.84, .brightness = 0.82 }, .{ .name = "Obsidian", .fundamental_hz = 950, .ratios = .{ 1, 2.21, 5, 8.86, 14.6, 20.4, 28.7, 37.1 }, .q = .{ 350, 920, 1580, 2200, 2580, 2920, 3260, 3600 }, .amplitude = .{ 0.76, 0.62, 0.38, 0.26, 0.16, 0.105, 0.07, 0.046 }, .mode_count = 8, .noise_color = 0.96, .brightness = 0.92 } };
    return &material_presets[@intCast(limitInt(0, 3, material_index))];
}

fn equalPowerLeft(pan: f64) f64 {
    return cos(clamp01(pan) * (pi / 2.0));
}

fn equalPowerRight(pan: f64) f64 {
    return sin(clamp01(pan) * (pi / 2.0));
}

fn centsToRatio(cents: f64) f64 {
    return pow(2, cents / 1200);
}

fn interpolateGeometric(a: f64, b: f64, amount: f64) f64 {
    const safe_a = @max(0.000001, a);
    const safe_b = @max(0.000001, b);
    return exp(@log(safe_a) + (@log(safe_b) - @log(safe_a)) * clamp01(amount));
}

fn couplingOf(voice: Voice) f64 {
    var value: f64 = 0;
    for (0..@intCast(voice.mode_count)) |mode| {
        const sign: f64 = if (@as(i32, @intCast(mode)) & 1 == 0) 1 else -1;
        value += voice.last_mode_samples[mode] * sign / fl(@as(i32, @intCast(mode)) + 1);
    }
    return limit(-1, 1, value);
}

fn processLimiter(sample: f64, envelope: *f64) f64 {
    const abs_sample = @abs(sample);
    envelope.* = @max(abs_sample, envelope.* * 0.9995);
    const reduction: f64 = if (envelope.* > 0.92) 0.92 / envelope.* else 1;
    return sample * reduction;
}

fn removeDc(sample: f64, x1: *f64, y1: *f64) f64 {
    const y = sample - x1.* + 0.995 * y1.*;
    x1.* = sample;
    y1.* = y;
    return y;
}

fn smootherStep(value: f64) f64 {
    const x = limit(0, 1, value);
    return x * x * x * (x * (x * 6 - 15) + 10);
}
