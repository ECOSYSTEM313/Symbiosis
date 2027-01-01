//! What Moog's synthesizers have beside the ladder, for eight voices at once:
//! the highpass 904B of the modular system, and its contour generator 911 with
//! what came later. The waves are in `vco.zig`, and the ladders in `vcf.zig`.
const std = @import("std");
const w = @import("../wide.zig");
const vcf = @import("../vcf.zig");
const V = w.V;
const all = w.all;
const Four = vcf.Four;
const Flags = @Vector(w.lanes, bool);
/// Long times move a voltage by less than single precision can tell.
const Fine = @Vector(w.lanes, f64);
const none: Flags = @splat(false);

/// The 904B: four capacitors in the way of the sound, and behind each of them two
/// transistors, one for each direction, that let it drain away. A quiet sound
/// sees a resistor there. For a loud one the two open up much further, so that
/// its peaks lose more than the rest. One is the thermal voltage here.
pub const Drains = struct {
    /// What is left behind each of the capacitors.
    v: Four = @splat(@splat(0)),
    /// What they hold, upside down, plus what half a sample of the current adds.
    held: Four = @splat(@splat(0)),
    rounds: usize = 0,
    /// The module has no knob for this, but the patent says how it is done: the
    /// output goes back to the input, and at 4 it whistles, as the ladder does.
    pub const top = 4.4;
    pub const bend = 1.0;
    /// A full sound, behind 33k and 300 ohms.
    pub const full = 0.35;
    /// Where the way back ends. Any louder, and the whistle would go sharp.
    const limit = 0.25;

    /// More than ever is left of `z` where a pair drains it. Newton's method
    /// comes down from there, and would take its time from further up.
    fn room(z: V, g: V) V {
        const U = @Vector(w.lanes, u32);
        const bits: V = @floatFromInt(@as(U, @bitCast(z / g * all(2) + all(1))));
        const log2 = bits * all(1.0 / 8388608.0) - all(127 - 0.0861);
        return @min(z, log2 * all(std.math.ln2));
    }
    pub fn tick(f: *Drains, x: V, g: V, c: *const vcf.Control) V {
        const k = c.k;
        const half = g * all(0.5);
        const loudest = @abs(x) + k * all(limit);
        var v = f.v;
        f.rounds = 0;
        while (f.rounds < vcf.most) {
            f.rounds += 1;
            const back = w.tanh(v[3] * all(1.0 / limit));
            var r: Four = undefined;
            var q: Four = undefined;
            var before = x - k * all(limit) * back;
            for (0..4) |i| {
                const e = w.exp(v[i]);
                const under = all(1) / e;
                // The difference has no digits left where both are nearly one, and
                // the last of a sound would never drain away.
                const s = v[i] * v[i];
                const few = v[i] * (all(1) + s * (all(1.0 / 6.0) + s * (all(1.0 / 120.0) + s * all(1.0 / 5040.0))));
                r[i] = before + f.held[i] - g * @select(f32, s < all(1), few, all(0.5) * (e - under)) - v[i];
                q[i] = all(1) / (all(1) + half * (e + under));
                before = v[i];
            }
            const by = vcf.solve(r, q, @splat(all(1)), k * (all(1) - back * back));
            var far: f32 = 0;
            var most = loudest;
            for (&v, by, f.held) |*a, b, held| {
                const end = room(most + @abs(held), g);
                const new = @min(end, @max(-end, a.* + b));
                far = @max(far, w.largest(new - a.*));
                a.* = new;
                most = @abs(new);
            }
            if (far < vcf.close) break;
        }
        var before = x - k * all(limit) * w.tanh(v[3] * all(1.0 / limit));
        for (v, &f.v, &f.held) |new, *old, *held| {
            // A voice that went wrong starts again.
            const good = @abs(new) < all(1e4);
            const across = new - before;
            held.* = @select(f32, good, across + across - held.*, all(0));
            old.* = @select(f32, good, new, all(0));
            before = new;
        }
        return f.v[3];
    }
};

/// The contour generator 911: a capacitor that is charged from twelve volts,
/// which ends at five and a half, and then falls to where the knob holds it. So
/// its attack is nearly a straight line. Before that it can wait, as behind the
/// trigger delay 911A. Later ones also stay at the top for a while, and go
/// around as long as the key is down.
pub const Contour = struct {
    voltage: Fine = @splat(0),
    /// What is left of the time that it waits or stays, from 1 to 0.
    left: Fine = @splat(0),
    waiting: Flags = none,
    attacking: Flags = none,
    staying: Flags = none,
    open: Flags = none,
    pushed: Flags = none,
    pub const aim = 12.0 / 5.5;
    /// What counts as the end of a fall, as a share of the whole way.
    const rest = 0.1188;
    /// For one sample: halvings of the way that is left, and shares of the time
    /// that it waits and stays.
    pub const Setup = struct {
        attack: V,
        decay: V,
        release: V,
        sustain: V,
        delay: f32 = 0,
        hold: f32 = 0,
        loops: bool = false,
    };
    pub const Times = struct { delay: f32 = 0, attack: f32, hold: f32 = 0, decay: f32, sustain: f32, release: f32, loops: bool = false };

    /// Times in seconds. The attack is over where it reaches the top, the others
    /// where little more than a tenth is left. Nobody waits for a millisecond, so
    /// that counts as nothing. `speed` is what each voice has for its own.
    pub fn setup(t: Times, rate: f32, speed: [3]V) Setup {
        const way = struct {
            fn f(halvings: f32, seconds: f32, hz: f32) V {
                return all(halvings / seconds / hz);
            }
            fn share(seconds: f32, hz: f32) f32 {
                return if (seconds <= 0.001) 0 else 1 / seconds / hz;
            }
        };
        const fall = -@log2(@as(f32, rest));
        return .{
            .attack = way.f(@log2(@as(f32, aim) / (aim - 1.0)), t.attack, rate) * speed[0],
            .decay = way.f(fall, t.decay, rate) * speed[1],
            .release = way.f(fall, t.release, rate) * speed[2],
            .sustain = all(t.sustain),
            .delay = way.share(t.delay, rate),
            .hold = way.share(t.hold, rate),
            .loops = t.loops,
        };
    }
    /// `faster` is how much faster all of it runs than it was set up for.
    pub fn tick(e: *Contour, s: *const Setup, gate: Flags, trigger: Flags, faster: V) V {
        const one: Fine = @splat(1);
        const zero: Fine = @splat(0);
        const begins = gate & (~e.open | (trigger & ~e.pushed));
        e.open = gate;
        e.pushed = trigger;
        const waits = begins & @as(Flags, @splat(s.delay > 0));
        e.waiting = gate & (e.waiting | waits);
        e.staying = gate & e.staying & ~begins;
        e.attacking = gate & ((e.attacking & ~begins) | (begins & ~waits));
        e.left = @select(f64, begins, one, e.left) - wide(faster * @select(f32, e.waiting, all(s.delay), all(s.hold)));
        const over = e.left <= zero;
        e.attacking = e.attacking | (e.waiting & over);
        e.waiting = e.waiting & ~over;
        e.staying = e.staying & ~over;
        // While it waits, what was there before goes on to die away.
        const falls = ~gate | e.waiting;
        const goal = @select(f32, falls, all(0), @select(f32, e.attacking, all(aim), s.sustain));
        const way = faster * @select(f32, falls, s.release, @select(f32, e.attacking, s.attack, s.decay));
        const next = @select(f64, e.staying, e.voltage, e.voltage + (wide(goal) - e.voltage) * wide(w.gone(way)));
        const there = e.attacking & (next >= one);
        e.attacking = e.attacking & ~there;
        if (s.hold > 0) {
            e.staying = e.staying | there;
            e.left = @select(f64, there, one, e.left);
        }
        // Nobody hears a hundred decibels down, and then a voice can rest.
        const rests = falls & (next < @as(Fine, @splat(1e-5)));
        e.voltage = @select(f64, there, one, @select(f64, rests, zero, next));
        if (s.loops) {
            const from = wide(s.sustain);
            const low = e.voltage - from <= (one - from) * @as(Fine, @splat(rest));
            e.attacking = e.attacking | (gate & ~e.waiting & ~e.staying & ~there & low);
        }
        return @floatCast(e.voltage);
    }
    fn wide(x: V) Fine {
        return x;
    }
};
