//! The ADSR envelope of GLIESE_710. Every stage bends like a capacitor.
const std = @import("std");
const m = @import("math.zig");
const Envelope = @This();
const over = 0.3;
const under = 0.0001;
pub const Setup = struct {
    attack: f32,
    decay: f32,
    sustain: f32,
    release: f32,
    /// Times in seconds.
    pub fn init(attack: f32, decay: f32, sustain: f32, release: f32, rate: f32) Setup {
        const f = struct {
            fn f(seconds: f32, r: f32) f32 {
                return if (seconds <= 0) 0 else @exp(-@log((1.0 + under) / under) / (seconds * r));
            }
        }.f;
        return .{ .attack = f(attack, rate), .decay = f(decay, rate), .sustain = m.clamp(sustain, 0, 1), .release = f(release, rate) };
    }
};
pub const Stage = enum { idle, attack, decay, sustain, release };

value: f32 = 0,
stage: Stage = .idle,

pub fn on(e: *Envelope) void {
    e.stage = .attack;
}
pub fn off(e: *Envelope) void {
    if (e.stage != .idle) e.stage = .release;
}
pub fn tick(e: *Envelope, s: *const Setup) f32 {
    switch (e.stage) {
        .idle => {},
        .attack => {
            e.value = s.attack * (e.value - (1 + over)) + 1 + over;
            if (e.value >= 1) {
                e.value = 1;
                e.stage = if (s.sustain >= 1 - 1e-4) .sustain else .decay;
            }
        },
        .decay => {
            e.value = s.decay * (e.value - s.sustain) + s.sustain;
            if (e.value <= s.sustain + 1e-4) {
                e.value = s.sustain;
                e.stage = .sustain;
            }
        },
        .sustain => e.value = s.sustain,
        .release => {
            e.value = s.release * (e.value - under) + under;
            if (e.value <= under + 1e-4) {
                e.value = 0;
                e.stage = .idle;
            }
        },
    }
    return e.value;
}
