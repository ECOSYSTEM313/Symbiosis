//! The small circuits around the chips.
const std = @import("std");
const m = @import("math.zig");

/// Two flip-flops of a CMOS 4013, each dividing by two. They count the resets
/// of an oscillator, so what they put out stays locked to it.
pub const Divider = struct {
    first: bool = false,
    second: bool = false,
    pub fn clock(d: *Divider) void {
        d.first = !d.first;
        if (d.first) d.second = !d.second;
    }
};

/// A capacitor in the way of a direct voltage.
pub const Coupling = struct {
    voltage: f64 = 0,
    /// `leak` is the share of its charge that goes in one sample.
    pub fn tick(c: *Coupling, x: f64, leak: f64) f64 {
        const y = x - c.voltage;
        c.voltage += y * leak;
        return y;
    }
};

/// A capacitor that is charged through one resistor and discharged through two
/// others. A comparator ends the attack once the peak is reached, long before
/// the capacitor gets to the voltage it is drawn towards. Peak is 1 here.
pub const Envelope = struct {
    /// What stays of the way to go after one sample.
    pub const Setup = struct {
        attack: f64,
        decay: f64,
        release: f64,
        sustain: f64,
        /// The voltage that the attack heads for.
        aim: f64,
    };
    voltage: f64 = 0,
    attacking: bool = false,
    open: bool = false,
    /// Starts over from wherever the capacitor is.
    pub fn trigger(e: *Envelope) void {
        e.attacking = true;
    }
    pub fn gate(e: *Envelope, open: bool) void {
        if (open and !e.open) e.attacking = true;
        e.open = open;
    }
    pub fn tick(e: *Envelope, s: *const Setup) f64 {
        if (!e.open) {
            e.attacking = false;
            e.voltage *= s.release;
        } else if (e.attacking) {
            e.voltage = s.aim + (e.voltage - s.aim) * s.attack;
            if (e.voltage >= 1) {
                e.voltage = 1;
                e.attacking = false;
            }
        } else if (e.voltage > s.sustain) {
            // The transistor for the decay can only draw charge out.
            e.voltage = s.sustain + (e.voltage - s.sustain) * s.decay;
        }
        return e.voltage;
    }
};

/// An integrator between two thresholds: a triangle, and the square that says
/// which way it runs. `value` is random and changes when the square goes up.
pub const Lfo = struct {
    phase: f64 = 0,
    value: f64 = 0,
    fresh: bool = true,
    pub fn reset(l: *Lfo) void {
        l.phase = 0;
        l.fresh = true;
    }
    /// Goes to where another clock is. Backwards means that it came around.
    pub fn follow(l: *Lfo, phase: f64) void {
        if (phase < l.phase - 0.5) l.fresh = true;
        l.phase = phase;
    }
    pub fn high(l: *const Lfo) bool {
        return l.phase < 0.5;
    }
    pub fn triangle(l: *const Lfo) f64 {
        return 1 - 4 * @abs(l.phase - 0.5);
    }
    /// `cycles` is the frequency times the length of a sample.
    pub fn tick(l: *Lfo, cycles: f64, random: *m.Random) void {
        l.phase += cycles;
        if (l.phase >= 1) {
            l.phase -= @floor(l.phase);
            l.fresh = true;
        }
        if (!l.fresh) return;
        l.fresh = false;
        // Six bits, as they leave the processor's converter.
        l.value = @as(f64, @floatFromInt(random.next() >> 26)) * (2.0 / 63.0) - 1;
    }
};

/// The hiss of a transistor junction after two poles. Its strength is 1.
pub const Noise = struct {
    a: f64 = 0,
    b: f64 = 0,
    pub const Setup = struct {
        reach: f64,
        gain: f64,
        pub fn init(hz: f64, rate: f64) Setup {
            // Two equal poles let through as much as a sharp filter at pi/4 of the corner.
            return .{ .reach = 1 - @exp(-std.math.tau * hz / rate), .gain = @sqrt(3 * rate / (2 * (std.math.pi / 4.0) * hz)) };
        }
    };
    pub fn tick(n: *Noise, s: *const Setup, random: *m.Random) f64 {
        n.a += (random.bipolar() * s.gain - n.a) * s.reach;
        n.b += (n.a - n.b) * s.reach;
        return n.b;
    }
};

/// The current through a base-emitter junction and a resistor in a row, for
/// the voltage across both. Given and returned as shares of a full scale, it
/// is linear above the threshold and vanishes below it.
pub const Junction = struct {
    /// Where the current begins, and how gently, as shares of the full scale.
    start: f64,
    knee: f64,
    pub fn at(j: Junction, x: f64) f64 {
        const y = (x - j.start) / j.knee;
        // Exponentials are slow, and far from the knee they change nothing.
        const current = if (y > 30) y else if (y < -30) 0 else @log(1 + @exp(y));
        return current * j.knee / (1 - j.start);
    }
};
