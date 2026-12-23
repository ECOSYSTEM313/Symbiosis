//! Spectre-Filter's colour stage: tubes, transistors and iron. One channel.
const std = @import("std");
const Color = @This();
pub const names = [_][]const u8{ "Tube warm", "Tube clean", "Tube hot", "British A", "American", "Germanium", "Hybrid", "Clean iron" };
pub const Model = enum { tube_warm, tube_clean, tube_hot, british, american, germanium, hybrid, iron };
/// `drive` in decibels up to 30, `tone` from -1 to 1, the others from 0 to 1.
pub const Setup = struct {
    model: Model,
    character: f32,
    mix: f32,
    tone: f32,
    /// How far the tone and smoothing filters move per frame.
    split: f32,
    smooth: f32,
    drive: f32 = 1,
    makeup: f32 = 1,
    pub fn init(model: Model, drive: f32, tone: f32, character: f32, mix: f32, rate: f32) Setup {
        var s = Setup{ .model = model, .character = character, .mix = mix, .tone = tone, .split = reach(if (tone < 0) 1200 else 4500, rate), .smooth = reach(rate * 0.38, rate) };
        s.push(drive);
        return s;
    }
    pub fn push(s: *Setup, drive: f32) void {
        const db = std.math.clamp(drive, 0, 30);
        s.drive = std.math.pow(f32, 10, db / 20);
        s.makeup = std.math.pow(f32, 10, -db * 0.35 / 20);
    }
    fn reach(hz: f32, rate: f32) f32 {
        return 1 - @exp(-std.math.tau * std.math.clamp(hz, 20, rate * 0.45) / rate);
    }
};
tube: f32 = 0,
transistor: f32 = 0,
flux: f32 = 0,
history: [4]f32 = @splat(0),
head: u2 = 0,
low: f32 = 0,
last: f32 = 0,

pub fn tick(c: *Color, s: *const Setup, input: f32) f32 {
    const dry = tame(input);
    const x = dry * s.drive;
    const k = s.character;
    var wet = switch (s.model) {
        .tube_warm => c.triode(x, 0.48 + k * 0.28, 1.15, 0.48),
        .tube_clean => c.triode(x, 0.24 + k * 0.18, 0.85, 0.22),
        .tube_hot => c.triode(x, 0.64 + k * 0.32, 1.95, 0.78),
        .british => c.solid(x, 0.30, 0.18 + k * 0.18, 1.9),
        .american => c.solid(x, 0.48, 0.08 + k * 0.12, 3.2),
        .germanium => c.germanium(x, k),
        .hybrid => c.iron(c.solid(c.triode(x, 0.38 + k * 0.22, 1.05, 0.36), 0.36, 0.12 + k * 0.16, 2.4), 0.45 + k * 0.4, 0.14),
        .iron => c.iron(x, 0.20 + k * 0.32, 0.035),
    };
    switch (s.model) {
        .tube_warm, .british, .american => wet = c.iron(wet, 0.20 + k * 0.28, 0.06 + k * 0.08),
        else => {},
    }
    c.low += (wet - c.low) * s.split;
    wet = if (s.tone < 0) lerp(wet, c.low, -s.tone * 0.55) else tame(wet + (wet - c.low) * s.tone * 0.38);
    c.last += (wet - c.last) * s.smooth;
    return tame(lerp(dry, c.last * s.makeup, s.mix));
}
fn triode(c: *Color, x: f32, asymmetry: f32, hardness: f32, memory: f32) f32 {
    const bias = 0.035 + asymmetry * 0.14;
    const grid = x + bias;
    const negative = std.math.pow(f32, @max(0, -grid) * (1 + hardness * 0.55), 1 + hardness * 0.08);
    // At rest the curve goes through zero.
    const y = plate(@max(0, grid), asymmetry, hardness) - negative / (1 + negative * (1 + asymmetry * 0.3)) * (0.72 + asymmetry * 0.22) - plate(bias, asymmetry, hardness);
    const drag = std.math.tanh(y - c.tube) * memory * 0.09;
    c.tube = lerp(c.tube, y, 0.42);
    return clip(y - drag, 0.08 + hardness * 0.12);
}
fn plate(x: f32, asymmetry: f32, hardness: f32) f32 {
    const y = std.math.pow(f32, x * (1.25 + hardness), 1 + asymmetry * 0.22);
    return y / (1 + y * (0.8 + hardness * 0.25));
}
fn solid(c: *Color, x: f32, feedback: f32, bias: f32, hardness: f32) f32 {
    const biased = x + bias;
    const vt = 0.045 - feedback * 0.025;
    const open = diode(@max(0, biased), vt, hardness) - diode(@max(0, -biased), vt * 1.14, hardness * 0.92) - diode(bias, vt, hardness);
    const bent = open - open * open * open * (0.035 + (1 - feedback) * 0.05);
    c.transistor += std.math.clamp(lerp(bent, x, feedback) - c.transistor, -0.35, 0.35) * 0.78;
    return clip(c.transistor, 0.05 + hardness * 0.08);
}
fn germanium(c: *Color, x: f32, k: f32) f32 {
    const bias = 0.025 + k * 0.06;
    const y = if (@abs(x) < 0.045 + k * 0.035) x * (0.58 + k * 0.2) else x;
    c.transistor = lerp(c.transistor, @abs(y), 0.045 + k * 0.04);
    return clip((std.math.tanh(y + bias) - std.math.tanh(bias)) * (1 - c.transistor * 0.08), 0.16 + k * 0.24);
}
fn iron(c: *Color, x: f32, saturation: f32, coercivity: f32) f32 {
    const ideal = std.math.tanh(x * (1 + saturation * 2.5)) * (1 + saturation * 0.35);
    const mobility = 1 / (1 + coercivity * (1 - @min(1, @abs(c.flux))));
    c.flux += (ideal - c.flux) * (0.16 * mobility);
    c.history[c.head] = c.flux;
    c.head +%= 1;
    const h = c.history;
    return lerp(x, c.flux * 0.82 + (h[0] + h[1] + h[2] + h[3]) * 0.25 * 0.18, @min(0.85, 0.24 + saturation * 0.45));
}
fn diode(x: f32, vt: f32, hardness: f32) f32 {
    const y = std.math.expm1(std.math.clamp(x / vt, 0, 24)) * 0.00008;
    return y / std.math.pow(f32, 1 + y / hardness, 1 / hardness);
}
fn clip(x: f32, amount: f32) f32 {
    const drive = 1 + amount * 8;
    return std.math.tanh(x * drive) / std.math.tanh(drive);
}
fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * std.math.clamp(t, 0, 1);
}
fn tame(x: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, -8, 8) else 0;
}
