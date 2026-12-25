//! The small modules of a synthesizer for eight voices at once: an amplifier,
//! an envelope, noise that can be held, and a ring modulator.
const std = @import("std");
const w = @import("wide.zig");
const V = w.V;
const all = w.all;
const Flags = @Vector(w.lanes, bool);

/// The BA662 and its relatives: the current that sets the volume, times the
/// law of a differential pair. `drive` is how far the sound goes into it, and
/// quiet sounds come out as loud as they went in when `bias` is 1.
pub fn amplify(x: V, bias: V, drive: f32) V {
    return bias * w.tanh(x * all(drive)) * all(1 / drive);
}

/// A capacitor that is charged through one resistor and discharged through two
/// others, as `circuits.Envelope` for a single voice.
pub const Envelope = struct {
    pub const Setup = @import("circuits.zig").Envelope.Setup;
    voltage: V = @splat(0),
    attacking: Flags = @splat(false),
    open: Flags = @splat(false),
    pub fn tick(e: *Envelope, s: *const Setup, gate: Flags) V {
        const v = e.voltage;
        const f = struct {
            fn f(x: f64) V {
                return @splat(@floatCast(x));
            }
        }.f;
        e.attacking = @select(bool, gate, e.attacking | (gate & !e.open), @as(Flags, @splat(false)));
        e.open = gate;
        const up = @min(all(1), f(s.aim) + (v - f(s.aim)) * f(s.attack));
        const falls = v > f(s.sustain);
        const down = @select(f32, falls, f(s.sustain) + (v - f(s.sustain)) * f(s.decay), v);
        // Nobody hears a hundred decibels down, and then a voice can rest.
        const fades = v * f(s.release);
        e.voltage = @select(f32, gate, @select(f32, e.attacking, up, down), @select(f32, fades > all(1e-5), fades, all(0)));
        e.attacking = e.attacking & (e.voltage < all(1));
        return e.voltage;
    }
    /// Times in seconds. The attack is over where it reaches the top, the
    /// others where little more than a tenth is left.
    pub fn setup(attack: f64, decay: f64, sustain: f64, release: f64, rate: f64) Setup {
        const aim = 1.745;
        const stays = @import("math.zig").remains;
        return .{
            .attack = stays(1 / rate, attack / @log(aim / (aim - 1.0))),
            .decay = stays(1 / rate, decay / 2.13),
            .release = stays(1 / rate, release / 2.13),
            .sustain = sustain,
            .aim = aim,
        };
    }
};

/// The envelope of a filter in Yamaha's CS-80, which swoops. It waits below
/// where the filter is set, by `dip`, rises past it to `peak` above it, comes
/// back to where the filter is set and stays there, and once the key is up goes
/// down again to where it waited. Nothing of it is taken from a schematic: the
/// curves are those of a capacitor, as in the other envelopes here.
pub const Swoop = struct {
    voltage: V = @splat(0),
    /// Where the waiting began, which is only known once the knob is.
    begun: Flags = @splat(false),
    attacking: Flags = @splat(false),
    open: Flags = @splat(false),
    pub const Setup = struct { attack: f64, decay: f64, release: f64, dip: f32, peak: f32 };
    pub fn tick(e: *Swoop, s: *const Setup, gate: Flags) V {
        const f = struct {
            fn f(x: f64) V {
                return @splat(@floatCast(x));
            }
        }.f;
        const low: V = @splat(-s.dip);
        const high: V = @splat(s.peak);
        e.voltage = @select(f32, e.begun, e.voltage, low);
        e.begun = @splat(true);
        e.attacking = @select(bool, gate, e.attacking | (gate & !e.open), @as(Flags, @splat(false)));
        e.open = gate;
        const v = e.voltage;
        // As any capacitor, it heads past where the attack ends.
        const aim = low + (high - low) * f(1.745);
        const up = @min(high, aim + (v - aim) * f(s.attack));
        const down = v * f(s.decay);
        const away = low + (v - low) * f(s.release);
        const held = @select(f32, e.attacking, up, down);
        e.voltage = @select(f32, gate, held, @select(f32, @abs(away - low) > all(1e-5), away, low));
        e.attacking = e.attacking & (e.voltage < high - all(1e-6));
        return e.voltage;
    }
    /// Times in seconds, as those of the other envelopes.
    pub fn setup(attack: f64, decay: f64, release: f64, dip: f32, peak: f32, rate: f64) Setup {
        const stays = @import("math.zig").remains;
        return .{
            .attack = stays(1 / rate, attack / @log(1.745 / 0.745)),
            .decay = stays(1 / rate, decay / 2.13),
            .release = stays(1 / rate, release / 2.13),
            .dip = dip,
            .peak = peak,
        };
    }
};

/// White noise, the same with less treble, and a voltage that is taken now and
/// then and held.
pub const Noise = struct {
    random: w.Random,
    pink: [3]V = @splat(@splat(0)),
    phase: V = @splat(0),
    held: V = @splat(0),
    slewed: V = @splat(0),
    high: Flags = @splat(false),
    fresh: bool = true,
    pub const Out = struct { white: V, pink: V, held: V };
    /// `clock` takes a new value when it goes up. Without one, the inner clock
    /// does, `cycles` times per sample. `slew` is the way to it per sample.
    pub fn tick(n: *Noise, from: ?V, clock: ?V, cycles: f32, slew: f32) Out {
        const white = n.random.bipolar();
        // Paul Kellet's three poles, which fall by 3 dB per octave.
        n.pink[0] = n.pink[0] * all(0.99765) + white * all(0.0990460);
        n.pink[1] = n.pink[1] * all(0.96300) + white * all(0.2965164);
        n.pink[2] = n.pink[2] * all(0.57000) + white * all(1.0526913);
        const pink = (n.pink[0] + n.pink[1] + n.pink[2] + white * all(0.1848)) * all(0.25);
        var take: Flags = undefined;
        if (clock) |c| {
            const now = c >= all(0.5);
            take = now & !n.high;
            n.high = now;
        } else {
            n.phase += all(cycles);
            take = n.phase >= all(1);
            n.phase -= @floor(n.phase);
        }
        if (n.fresh) take = @splat(true);
        n.fresh = false;
        n.held = @select(f32, take, from orelse white, n.held);
        n.slewed = if (slew >= 1) n.held else n.slewed + (n.held - n.slewed) * all(slew);
        return .{ .white = white, .pink = pink, .held = n.slewed };
    }
};

/// One sound sets the current of a differential pair that the other one drives.
/// Pairs that are not quite alike let some of both through.
pub fn ring(x: V, y: V, drive: f32, leak: f32) V {
    return w.tanh(x * all(drive)) * all(1 / drive) * y + (x + y) * all(leak * 0.25);
}
