//! What stands around the oscillators and the filters in Sequential's
//! synthesizers, for eight voices at once: an envelope whose times are voltages,
//! two amplifiers that put a voice into its place, the stick that mixes four
//! sounds, and a whole voice on one chip.
const std = @import("std");
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const cells = @import("cells.zig");
const Vco = @import("vco.zig");
const V = w.V;
const all = w.all;
const Flags = @Vector(w.lanes, bool);
/// Long times move a voltage by less than single precision can tell.
const Fine = @Vector(w.lanes, f64);
const none: Flags = @splat(false);

/// Doug Curtis' CEM3310, which the SSM2056 is much alike: one capacitor that
/// always heads for some voltage, at a speed that a voltage sets. The attack
/// heads for 6.5 volts and turns at 5. A push at the trigger begins it again
/// while the gate is open.
pub const Adsr = struct {
    voltage: Fine = @splat(0),
    attacking: Flags = none,
    open: Flags = none,
    pushed: Flags = none,
    pub const aim = 1.3;
    /// Halvings of the way that is left, in one sample, for each voice.
    pub const Setup = struct { attack: V, decay: V, release: V, sustain: V };

    /// Times in seconds. The attack is over where it reaches the top, the others
    /// where little more than a tenth is left. No two chips are quite as fast,
    /// so each voice has its share.
    pub fn setup(attack: f32, decay: f32, sustain: f32, release: f32, rate: f32, speed: [3]V) Setup {
        const ways: [3]f32 = .{ @log2(@as(f32, aim) / (aim - 1.0)) / attack, 2.13 / std.math.ln2 / decay, 2.13 / std.math.ln2 / release };
        return .{ .attack = all(ways[0] / rate) * speed[0], .decay = all(ways[1] / rate) * speed[1], .release = all(ways[2] / rate) * speed[2], .sustain = all(sustain) };
    }
    /// `faster` is how much faster all of it runs than it was set up for.
    pub fn tick(e: *Adsr, s: *const Setup, gate: Flags, trigger: Flags, faster: V) V {
        const begins = gate & (~e.open | (trigger & ~e.pushed));
        e.open = gate;
        e.pushed = trigger;
        e.attacking = gate & (e.attacking | begins);
        const goal = @select(f32, gate, @select(f32, e.attacking, all(aim), s.sustain), all(0));
        const way = faster * @select(f32, gate, @select(f32, e.attacking, s.attack, s.decay), s.release);
        const next = e.voltage + (wide(goal) - e.voltage) * wide(gone(way));
        const there = e.attacking & (next >= @as(Fine, @splat(1)));
        e.attacking = e.attacking & ~there;
        // Nobody hears a hundred decibels down, and then a voice can rest.
        const rests = ~gate & (next < @as(Fine, @splat(1e-5)));
        e.voltage = @select(f64, there, @as(Fine, @splat(1)), @select(f64, rests, @as(Fine, @splat(0)), next));
        return @floatCast(e.voltage);
    }
    fn wide(x: V) Fine {
        return x;
    }
    /// What is gone of the way after so many halvings, also after very few.
    fn gone(halvings: V) V {
        const x = halvings * all(std.math.ln2);
        const few = x * (all(1) - x * (all(1.0 / 2.0) - x * (all(1.0 / 6.0) - x * (all(1.0 / 24.0) - x * all(1.0 / 120.0)))));
        return @select(f32, x < all(0.2), few, all(1) - w.exp2(-halvings));
    }
};

/// How a CEM3360 follows its voltage: as it is, or by as many decibels for each
/// step, which makes the end of an envelope shorter. The second law begins 60
/// decibels down and leaves nothing below that.
pub fn loudness(cv: V, by_decibels: bool) V {
    const x = @min(all(1), @max(all(0), cv));
    return if (by_decibels) (w.exp2(x * all(9.96578)) - all(1)) * all(1.0 / 999.0) else x;
}
/// The two halves of the chip for the left and the right, from -1 to 1. They
/// add up to the same power everywhere, and in the middle nothing changes.
pub fn sides(place: V) [2]V {
    const x = @min(all(1), @max(all(-1), place)) * all(std.math.pi / 4.0);
    const s = x * x;
    const sine = x * (all(1) - s * (all(1.0 / 6.0) - s * (all(1.0 / 120.0) - s * all(1.0 / 5040.0))));
    const cosine = all(1) - s * (all(1.0 / 2.0) - s * (all(1.0 / 24.0) - s * all(1.0 / 720.0)));
    return .{ cosine - sine, cosine + sine };
}

/// The stick of the Prophet VS: four sounds at the corners of a square that
/// stands on one of them. A is at the left, B above, C at the right and D below.
pub fn stick(x: V, y: V) [4]V {
    const half = all(0.5);
    const p = @min(all(1), @max(all(0), half * (all(1) + x + y)));
    const q = @min(all(1), @max(all(0), half * (all(1) - x + y)));
    const p1 = all(1) - p;
    const q1 = all(1) - q;
    return .{ p1 * q, p * q, p * q1, p1 * q1 };
}

/// Moves the stick by itself, from point to point. Each point has the time that
/// it takes to get there. The third one holds while the key is down, or the way
/// begins again, and the last one is for the time after.
pub const Path = struct {
    pub const points = 5;
    pub const Loop = enum { off, from0, from1, from2, both0, both1, both2 };
    pub const Setup = struct {
        at: [points][2]f32 = @splat(.{ 0, 0 }),
        /// Shares of the way in one sample.
        pace: [points]f32 = @splat(1),
        loop: Loop = .off,
    };
    const Voice = struct {
        now: [2]f32 = .{ 0, 0 },
        from: [2]f32 = .{ 0, 0 },
        /// How much of the way to the next point is done.
        done: f32 = 1,
        to: u8 = points - 1,
        /// Between the last point and the first one of a loop, it may go back.
        back: bool = false,
        open: bool = false,

        /// Where it goes from the point that it has reached, if anywhere.
        fn next(v: *Voice, loop: Loop) ?u8 {
            const last = points - 2;
            if (v.to > last) return null;
            const first: u8, const returns = switch (loop) {
                .off => .{ last, false },
                .from0 => .{ 0, false },
                .from1 => .{ 1, false },
                .from2 => .{ 2, false },
                .both0 => .{ 0, true },
                .both1 => .{ 1, true },
                .both2 => .{ 2, true },
            };
            if (v.back and returns and v.to > first) return v.to - 1;
            v.back = v.to == last and returns;
            if (v.back) return last - 1;
            if (v.to < last) return v.to + 1;
            return if (loop == .off) null else first;
        }
    };
    voices: [w.lanes]Voice = @splat(.{}),

    fn head(v: *Voice, to: u8) void {
        v.from = v.now;
        v.to = to;
        v.done = 0;
    }
    pub fn tick(p: *Path, s: *const Setup, voice: usize, gate: bool, faster: f32) [2]f32 {
        const v = &p.voices[voice];
        if (gate != v.open) {
            v.open = gate;
            v.back = false;
            head(v, if (gate) 0 else points - 1);
        }
        const goal = s.at[v.to];
        if (v.done < 1) {
            // On the way back, a point is as far away as it was on the way there.
            v.done += faster * s.pace[if (v.back) v.to + 1 else v.to];
            if (v.done < 1) {
                for (&v.now, v.from, goal) |*x, a, b| x.* = a + (b - a) * v.done;
                return v.now;
            }
        }
        v.now = goal;
        if (v.next(s.loop)) |to| head(v, to);
        return v.now;
    }
};

/// Doug Curtis' CEM3394, which is a whole voice: the Six-Trak has six of them
/// and little else. An oscillator, a mixer for it and a sound from outside, a
/// filter that the oscillator's own triangle can move, and an amplifier.
pub const Cem3394 = struct {
    pub const Wave = enum { triangle, both, saw, off };
    pub const Setup = struct {
        vco: Vco.Setup = .{},
        wave: Wave = .saw,
        /// From 0 to 1.
        pulse: f32 = 0,
        /// From the oscillator alone at -1 to the outside alone at 1.
        balance: f32 = -1,
        /// How far the triangle moves the cutoff, up to twice as far as the
        /// cutoff itself is high.
        wobble: f32 = 0,
    };
    voices: [w.lanes]Vco,
    bank: vcf.Bank(cells.Cem3320) = .{},
    /// The voltage that comes out beside the oscillator, for other modules.
    osc: V = @splat(0),
    pub const top = cells.Cem3320.top;
    pub const over = vcf.Bank(cells.Cem3320).over;

    /// Where the waves meet, from the levels on the data sheet: 160 for a full
    /// pulse, 200 for a saw, 250 for a triangle and 330 for both of these.
    const saw = 1.0;
    const triangle = 250.0 / 200.0;
    const pulse = 160.0 / 200.0;
    const together = 330.0 / (250.0 + 200.0);

    pub fn init(seed: u32) Cem3394 {
        var x = Cem3394{ .voices = undefined };
        for (&x.voices, 0..) |*v, i| v.* = .init(seed +% @as(u32, @intCast(i)));
        // The sheet promises that the bass stays when the resonance rises, and
        // its filter gives back about as much as this.
        x.bank.core.bass = 0.2;
        return x;
    }
    /// One frame. `cycles` and `width` are the pitch and the pulse of each voice,
    /// `hz` the cutoff. Voices that nobody hears stand still.
    pub fn tick(x: *Cem3394, s: *const Setup, cycles: *const [w.lanes]f64, width: *const [w.lanes]f32, outside: V, hz: V, c: *const vcf.Control, times: usize, rate: f64, asleep: u8) V {
        var wave: [w.lanes]f32 = @splat(0);
        var three: [w.lanes]f32 = @splat(0);
        for (&x.voices, 0..) |*v, i| {
            if (asleep >> @intCast(i) & 1 != 0) continue;
            const y = v.tick(&s.vco, cycles[i], width[i], null, rate);
            three[i] = y[2];
            wave[i] = y[1] * pulse * s.pulse + switch (s.wave) {
                .triangle => y[2] * triangle,
                .both => (y[2] * triangle + y[0] * saw) * together,
                .saw => y[0] * saw,
                .off => 0,
            };
        }
        x.osc = wave;
        const inside = all(0.5 * (1 - s.balance));
        const other = all(0.5 * (1 + s.balance));
        const full = cells.Cem3320.full;
        const moved = hz * @max(all(0), all(1) + @as(V, three) * all(s.wobble));
        const in = @as(V, wave) * inside + outside * other;
        return x.bank.tick(in * all(full), moved, c, times) * all(1.0 / full);
    }
};
