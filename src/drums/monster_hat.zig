//! MONSTER HAT, a closed and open hi-hat of seven kinds.
//! Ported from github.com/deastrobooking/MONSTER_HAT.
const std = @import("std");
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
const tanh = math.tanh;
const clamp01 = math.clamp01;
const layerGain = math.layerGain;
const exp = math.exp;
const sin = math.sin;
const Self = @This();

pub const Flavor = enum(i32) { tr808_classic, tr909_crisp, cr78_percussive, simmons_sdsv, dmx_studio, dr110_glass, acidlab_miami };

pub const Parameters = struct {
    flavor: i32 = 0,
    open_decay: f64 = 0.82,
    closed_decay: f64 = 0.13,
    tone: f64 = 0.68,
    punch: f64 = 0.52,
    noise_level: f64 = 0.7,
    metallic: f64 = 0.66,
    choke: f64 = 0.82,
    drive: f64 = 0.28,
    output_gain: f64 = 0.82,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "flavor", .name = "MODEL", .labels = &.{ "808 Classic", "909 Crisp", "CR78 Perc", "Simmons SDSV", "DMX Studio", "DR110 Glass", "Acidlab Miami" }, .initial = 0 },
    .{ .field = "open_decay", .name = "OPEN DEC", .min = 80, .max = 3000, .initial = 820, .per = 1000, .log = true },
    .{ .field = "closed_decay", .name = "CLOSED D", .min = 15, .max = 1200, .initial = 130, .per = 1000, .log = true },
    share("tone", "TONE", 68),
    share("punch", "PUNCH", 52),
    share("noise_level", "NOISE", 70),
    share("metallic", "METALLIC", 66),
    share("choke", "CHOKE", 82),
    share("drive", "DRIVE", 28),
    share("output_gain", "OUTPUT", 82),
};

const HatEnvelope = struct {
    sample_rate: f64 = 44100,
    level: f64 = 0,
    open_coeff: f64 = 0.9995,
    closed_coeff: f64 = 0.997,
    choke_coeff: f64 = 0.92,
    open_flag: bool = false,
    choking: bool = false,

    fn isOpen(self: *const HatEnvelope) bool {
        return self.open_flag;
    }

    pub fn prepare(self: *HatEnvelope, new_sample_rate: f64) void {
        self.sample_rate = @max(1000, new_sample_rate);
        self.setDecayTimes(0.82, 0.13, 0.82);
        self.reset();
    }

    pub fn reset(self: *HatEnvelope) void {
        self.level = 0;
        self.open_flag = false;
        self.choking = false;
    }

    fn setDecayTimes(self: *HatEnvelope, open_seconds: f64, closed_seconds: f64, choke_amount: f64) void {
        self.open_coeff = self.coefficientFromSeconds(limit(0.08, 3, open_seconds));
        self.closed_coeff = self.coefficientFromSeconds(limit(0.015, 1.2, closed_seconds));
        const fast_choke_seconds = 0.01 + (1 - limit(0, 1, choke_amount)) * 0.07;
        self.choke_coeff = self.coefficientFromSeconds(fast_choke_seconds);
    }

    pub fn trigger(self: *HatEnvelope, open: bool, velocity: f64) void {
        self.open_flag = open;
        self.choking = false;
        self.level = limit(0, 1.25, velocity);
    }

    fn closeNow(self: *HatEnvelope) void {
        self.open_flag = false;
        self.choking = true;
    }

    fn process(self: *HatEnvelope) f64 {
        if (self.level <= 0) return 0;
        self.level *= if (self.choking) self.choke_coeff else if (self.open_flag) self.open_coeff else self.closed_coeff;
        if (self.level < 0.00003) {
            self.level = 0;
            self.choking = false;
        }
        return self.level;
    }

    pub fn isActive(self: *const HatEnvelope) bool {
        return self.level > 0.00003;
    }

    fn coefficientFromSeconds(self: *const HatEnvelope, seconds: f64) f64 {
        return exp(@log(@as(f64, 0.001)) / secondsToSamples(seconds, self.sample_rate));
    }
};
parameters: Parameters = .{},
sample_rate: f64 = 44100,
inverse_sample_rate: f64 = 1.0 / 44100.0,
trigger_velocity: f64 = 1,
trigger_age_samples: f64 = 0,
envelope: HatEnvelope = .{},
metal_phase: [6]f64 = @splat(0),
metal_frequency: [6]f64 = @splat(0),
glass_phase: [4]f64 = @splat(0),
glass_frequency: [4]f64 = @splat(0),
transient_level: f64 = 0,
transient_coeff: f64 = 0.92,
decimation_phase: f64 = 0,
held_noise: f64 = 0,
hiss_state: f64 = 0,
crackle_state: f64 = 0,
miami_low: f64 = 0,
miami_high: f64 = 0,
hp_state: f64 = 0,
lp_state: f64 = 0,
tone_band_low: f64 = 0,
tone_band_band: f64 = 0,
output_state: f64 = 0,
feedback_state: f64 = 0,
high_pass_coeff: f64 = 0.96,
low_pass_coeff: f64 = 0.36,
random: Random = .{ .seed = 0x4d484154 },

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = @max(1000, new_sample_rate);
    self.inverse_sample_rate = 1 / self.sample_rate;
    self.envelope.prepare(self.sample_rate);
    const metal_base: [6]f64 = .{ 205.35, 304.41, 369.64, 522.71, 540.54, 800 };
    const glass_base: [4]f64 = .{ 358, 536, 721, 1012 };
    self.metal_frequency = metal_base;
    self.glass_frequency = glass_base;
    self.updateCoefficients();
    self.reset();
}

pub fn reset(self: *Self) void {
    self.envelope.reset();
    self.resetVoiceState();
    self.hp_state = 0;
    self.lp_state = 0;
    self.tone_band_low = 0;
    self.tone_band_band = 0;
    self.output_state = 0;
    self.feedback_state = 0;
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    self.parameters = new_parameters;
    self.updateCoefficients();
}

pub fn trigger(self: *Self, open: bool, velocity: f64) void {
    self.trigger_velocity = limit(0, 1, velocity);
    self.trigger_age_samples = 0;
    self.envelope.trigger(open, 0.18 + self.trigger_velocity * 1.02);
    self.resetVoiceState();
    self.transient_level = self.trigger_velocity * (0.32 + 0.75 * clamp01(self.parameters.punch));
}

pub fn closeFoot(self: *Self) void {
    self.envelope.closeNow();
}

pub fn next(self: *Self) f64 {
    const amp = self.envelope.process();
    if (amp <= 0 and @abs(self.output_state) < 0.00002) return 0;
    var signal: f64 = 0;
    if (amp > 0) {
        signal = self.generateFlavorSample();
        const transient_noise = self.randomBipolar() * 0.55 + self.generate808() * 0.18;
        signal += transient_noise * self.transient_level;
        self.transient_level *= self.transient_coeff;
        signal *= amp;
    }
    signal = self.highPass(signal);
    signal = self.lowPass(signal);
    const resonant_ping = self.bandPass(signal + self.feedback_state * 0.08, 4500 + clamp01(self.parameters.tone) * 7800, 0.7 + clamp01(self.parameters.metallic) * 6, &self.tone_band_low, &self.tone_band_band);
    signal = signal * 0.82 + resonant_ping * (0.08 + clamp01(self.parameters.metallic) * 0.18);
    const drive = 1 + clamp01(self.parameters.drive) * 5;
    signal = tanh((signal + self.feedback_state * clamp01(self.parameters.drive) * 0.16) * drive);
    self.output_state = self.output_state * 0.58 + signal * 0.42;
    self.feedback_state = self.output_state;
    const output = self.output_state * self.parameters.output_gain * 0.95;
    self.trigger_age_samples += 1;
    return limit(-1, 1, output);
}

pub fn isActive(self: *const Self) bool {
    return self.envelope.isActive() or @abs(self.output_state) > 0.00002;
}

fn updateCoefficients(self: *Self) void {
    self.envelope.setDecayTimes(self.parameters.open_decay, self.parameters.closed_decay, self.parameters.choke);
    const tone = clamp01(self.parameters.tone);
    const hp_cutoff = 650 + tone * tone * 5200;
    const lp_cutoff = 5200 + tone * 15500;
    self.high_pass_coeff = exp(-tau * hp_cutoff * self.inverse_sample_rate);
    self.low_pass_coeff = 1 - exp(-tau * limit(200, self.sample_rate * 0.45, lp_cutoff) * self.inverse_sample_rate);
    const transient_seconds = 0.0012 + clamp01(self.parameters.punch) * 0.008;
    self.transient_coeff = exp(@log(@as(f64, 0.001)) / secondsToSamples(transient_seconds, self.sample_rate));
}

pub fn resetVoiceState(self: *Self) void {
    @memset(&self.metal_phase, 0);
    @memset(&self.glass_phase, 0);
    self.transient_level = 0;
    self.decimation_phase = 0;
    self.held_noise = self.randomBipolar();
    self.hiss_state = 0;
    self.crackle_state = 0;
    self.miami_low = 0;
    self.miami_high = 0;
}

fn generate808(self: *Self) f64 {
    const tone_offset = 0.92 + clamp01(self.parameters.tone) * 0.25;
    var metallic: f64 = 0;
    for (0..self.metal_phase.len) |index| {
        self.metal_phase[index] += tau * self.metal_frequency[index] * tone_offset * self.inverse_sample_rate;
        if (self.metal_phase[index] >= tau) self.metal_phase[index] -= tau * @floor(self.metal_phase[index] / tau);
        const square: f64 = if (self.metal_phase[index] < pi) 1 else -1;
        metallic += square * @as(f64, if (index % 2 == 0) 1 else -0.82);
    }
    metallic /= fl(self.metal_phase.len);
    const noise = self.randomBipolar();
    const metal_amount = layerGain(self.parameters.metallic);
    const noise_amount = layerGain(self.parameters.noise_level);
    return metallic * (0.3 + metal_amount * 0.95) + noise * (0.12 + noise_amount * 0.72);
}

fn generate909(self: *Self) f64 {
    const hold_samples = limit(1, 18, 12 - clamp01(self.parameters.tone) * 9);
    self.decimation_phase += 1;
    if (self.decimation_phase >= hold_samples) {
        self.decimation_phase -= hold_samples;
        self.held_noise = self.quantisedNoise(64);
    }
    const age = self.trigger_age_samples * self.inverse_sample_rate;
    const pitch_tone = sin(tau * (740 + self.parameters.tone * 2100) * age);
    const shard = self.bandPass(self.held_noise + pitch_tone * 0.18, 6200 + self.parameters.tone * 8200, 1.4 + self.parameters.metallic * 6, &self.miami_low, &self.miami_high);
    return self.held_noise * (0.52 + self.parameters.noise_level * 0.34) + shard * 0.72;
}

fn generateCR78(self: *Self) f64 {
    const age = self.trigger_age_samples * self.inverse_sample_rate;
    const burst = exp(-age / 0.03);
    const tick = sin(tau * (1550 + self.parameters.tone * 4200) * age);
    return (self.randomBipolar() * 0.92 + tick * 0.18) * burst * (0.55 + self.parameters.noise_level * 0.55);
}

fn generateSimmons(self: *Self) f64 {
    const noise = self.randomBipolar();
    self.hiss_state = self.hiss_state * 0.965 + noise * 0.035;
    self.crackle_state = self.crackle_state * 0.2 + self.quantisedNoise(16) * 0.8;
    const body = self.bandPass(self.hiss_state + self.crackle_state * 0.6, 2600 + self.parameters.tone * 6800, 0.9 + self.parameters.punch * 6.5, &self.miami_low, &self.miami_high);
    return body * 1.35 + self.crackle_state * (0.12 + self.parameters.punch * 0.34);
}

fn generateDMX(self: *Self) f64 {
    const age = self.trigger_age_samples * self.inverse_sample_rate;
    const vca = exp(-age / @as(f64, if (self.envelope.isOpen()) 0.2 else 0.055));
    self.decimation_phase += 1;
    if (self.decimation_phase >= 3) {
        self.decimation_phase -= 3;
        self.held_noise = self.quantisedNoise(256);
    }
    return (self.held_noise * 0.86 + self.randomBipolar() * 0.14) * vca * (0.7 + self.parameters.noise_level * 0.55);
}

fn generateDR110(self: *Self) f64 {
    var oscillators: f64 = 0;
    const bright = 0.96 + self.parameters.tone * 0.38;
    for (0..self.glass_phase.len) |index| {
        self.glass_phase[index] += tau * self.glass_frequency[index] * bright * self.inverse_sample_rate;
        if (self.glass_phase[index] >= tau) self.glass_phase[index] -= tau * @floor(self.glass_phase[index] / tau);
        const triangle = std.math.asin(sin(self.glass_phase[index])) * (2.0 / pi);
        oscillators += triangle;
    }
    oscillators /= fl(self.glass_phase.len);
    return oscillators * (0.42 + self.parameters.metallic * 0.65) + self.randomBipolar() * (0.18 + self.parameters.noise_level * 0.55);
}

fn generateMiami(self: *Self) f64 {
    self.decimation_phase += 1;
    if (self.decimation_phase >= 2) {
        self.decimation_phase -= 2;
        self.held_noise = self.quantisedNoise(32);
    }
    const lp_alpha = limit(0.001, 0.98, (900 + self.parameters.tone * 7800) * self.inverse_sample_rate);
    self.miami_low += (self.held_noise - self.miami_low) * lp_alpha;
    const hp_alpha = limit(0.001, 0.98, (850 + self.parameters.tone * 6200) * self.inverse_sample_rate);
    self.miami_high += (self.miami_low - self.miami_high) * hp_alpha;
    const crushed = self.miami_low - self.miami_high;
    return tanh(crushed * (1.8 + self.parameters.drive * 4)) * (0.85 + self.parameters.noise_level * 0.4);
}

fn generateFlavorSample(self: *Self) f64 {
    switch (@as(Flavor, @fromBackingInt(@intCast(limitInt(0, 6, self.parameters.flavor))))) {
        .tr808_classic => return self.generate808(),
        .tr909_crisp => return self.generate909(),
        .cr78_percussive => return self.generateCR78(),
        .simmons_sdsv => return self.generateSimmons(),
        .dmx_studio => return self.generateDMX(),
        .dr110_glass => return self.generateDR110(),
        .acidlab_miami => return self.generateMiami(),
    }
}

fn highPass(self: *Self, input: f64) f64 {
    self.hp_state = self.hp_state * self.high_pass_coeff + input * (1 - self.high_pass_coeff);
    return input - self.hp_state;
}

fn lowPass(self: *Self, input: f64) f64 {
    self.lp_state += (input - self.lp_state) * self.low_pass_coeff;
    return self.lp_state;
}

fn bandPass(self: *Self, input: f64, frequency_hz: f64, q: f64, low_state: *f64, band_state: *f64) f64 {
    const frequency = limit(0.001, 1.85, 2 * sin(pi * limit(20, self.sample_rate * 0.45, frequency_hz) * self.inverse_sample_rate));
    const damping = 1 / limit(0.35, 20, q);
    low_state.* += frequency * band_state.*;
    const high = input - low_state.* - damping * band_state.*;
    band_state.* += frequency * high;
    low_state.* = limit(-8, 8, low_state.*);
    band_state.* = limit(-8, 8, band_state.*);
    return band_state.*;
}

fn quantisedNoise(self: *Self, steps: i32) f64 {
    const clamped_steps = maxInt(2, steps);
    const raw = self.random.below(clamped_steps);
    return fl(raw) / fl(clamped_steps - 1) * 2 - 1;
}

fn randomBipolar(self: *Self) f64 {
    return self.random.float() * 2 - 1;
}

fn secondsToSamples(seconds: f64, sample_rate: f64) f64 {
    return @max(1, seconds * sample_rate);
}
