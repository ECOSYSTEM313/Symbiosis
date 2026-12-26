//! Foothills: a voltage that goes up and comes down again, after the Universal
//! Slope Generator of Serge and the function generators that came after it.
//! Set up one way it is an envelope, another way a low-frequency oscillator,
//! and another way it slows down whatever is put into it. It says when it has
//! reached the top and when it is back at the bottom, so that one can set off
//! the next.
const std = @import("std");
const Slope = @This();

pub const Mode = enum { trigger, cycle, hold, slew };

pub const Params = struct {
    mode: Mode = .trigger,
    /// Seconds from bottom to top, and back.
    rise: f32 = 0.01,
    fall: f32 = 0.3,
    /// 0 is straight. Above it, the way up starts gently and the way down
    /// leaves a long tail, as with an analog envelope. Below it, the other way
    /// round.
    curve: f32 = 0,
};
pub const Out = struct {
    /// 0 to 1, but for what is slowed down, which may be anything.
    value: f32,
    /// High from the top until the bottom is reached.
    falling: bool,
    /// A short pulse on arriving at the bottom.
    done: bool,
};

value: f32 = 0,
/// Which way it is going: 1 up, -1 down, 0 resting.
way: i2 = 0,
/// The share of the time that has gone, on the way it is going. It is counted
/// finely, since a long curved slope moves very little in one sample.
gone: f64 = 0,
/// The way that `gone` belongs to.
on: i2 = 0,
/// How much of the pulse at the bottom is left, in seconds.
pulse: f32 = 0,
high: bool = false,

/// How far a slope has come after the share `u` of its time.
fn bend(u: f32, curve: f32) f32 {
    const k = 1 + 3 * @abs(curve);
    return if (curve >= 0) std.math.pow(f32, u, k) else 1 - std.math.pow(f32, 1 - u, k);
}
/// And the other way round.
fn unbend(y: f32, curve: f32) f32 {
    const k = 1 + 3 * @abs(curve);
    return if (curve >= 0) std.math.pow(f32, y, 1 / k) else 1 - std.math.pow(f32, 1 - y, 1 / k);
}

/// `gate` is what comes in at the trigger, and `input` what is to be slowed.
pub fn tick(s: *Slope, p: *const Params, gate: bool, input: f32, rate: f32) Out {
    const rose = gate and !s.high;
    s.high = gate;
    s.pulse = @max(0, s.pulse - 1 / rate);
    if (p.mode == .slew) {
        const to = if (std.math.isFinite(input)) input else 0;
        const gap = to - s.value;
        const time = @max(1e-4, if (gap > 0) p.rise else p.fall);
        // In a straight line at no curve, and more like a capacitor with it.
        const straight = 1 / (time * rate);
        const soft = @abs(gap) * (1 - @exp(-4 / (time * rate)));
        const step = straight + (soft - straight) * @abs(p.curve);
        const was = s.way;
        s.value += std.math.clamp(gap, -step, step);
        s.way = if (@abs(to - s.value) < 1e-6) 0 else if (gap > 0) 1 else -1;
        if (s.way == 0 and was != 0) s.pulse = 0.001;
        return .{ .value = s.value, .falling = s.way < 0, .done = s.pulse > 0 };
    }
    s.value = std.math.clamp(s.value, 0, 1);
    switch (p.mode) {
        .trigger => if (rose) {
            s.way = 1;
        },
        .hold => s.way = if (gate) (if (s.value < 1) 1 else 0) else if (s.value > 0) -1 else 0,
        .cycle => if (rose) {
            s.way = 1;
        } else if (s.way == 0) {
            s.way = 1;
        },
        .slew => unreachable,
    }
    // A new way begins from where the voltage stands.
    if (s.way != s.on) {
        s.gone = if (s.way == 1) unbend(s.value, p.curve) else unbend(1 - s.value, -p.curve);
        s.on = s.way;
    }
    if (s.way == 1) {
        s.gone += 1 / (@max(1e-5, p.rise) * @as(f64, rate));
        if (s.gone >= 1) {
            s.value = 1;
            s.way = if (p.mode == .hold) 0 else -1;
        } else s.value = bend(@floatCast(s.gone), p.curve);
    } else if (s.way == -1) {
        s.gone += 1 / (@max(1e-5, p.fall) * @as(f64, rate));
        if (s.gone >= 1) {
            s.value = 0;
            s.way = 0;
            s.pulse = 0.001;
        } else s.value = 1 - bend(@floatCast(s.gone), -p.curve);
    }
    return .{ .value = s.value, .falling = s.way == -1, .done = s.pulse > 0 };
}
