//! Three filters that go their own ways, from published circuits and
//! measurements: two amplifiers that hold their own charge, inverters made for
//! logic in the place of amplifiers, and a bridge of diodes. All of them have
//! two poles, for eight voices at once.
const std = @import("std");
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const cells = @import("cells.zig");
const V = w.V;
const all = w.all;
const Law = cells.Law;

pub const Mode = enum { low, band, high, both };

/// How far a voltage is past the end of an amplifier, without what that is at
/// rest. The ends are softer than a corner.
fn past(comptime rail: f32, comptime soft: f32, x: V) Law {
    const rest = cells.Rest(rail, soft);
    const e = cells.edge(@abs(x) - all(rail), soft);
    const far = e.value - all(rest.value);
    return .{ .value = @select(f32, x < all(0), -far, far), .slope = e.slope };
}
/// Keeps what a filter knows, or starts a voice again that went wrong.
fn keep(good: @Vector(w.lanes, bool), new: V, now: *V, before: ?*V, held: *V) void {
    if (before) |b| b.* = @select(f32, good, now.*, all(0));
    now.* = @select(f32, good, new, all(0));
    held.* = @select(f32, good, now.* + now.* - held.*, all(0));
}

/// The filter of a Soviet synthesizer of 1982, from its schematics: two
/// KR140UD12, amplifiers whose speed follows a current, and no capacitor
/// anywhere. Each of them is an integrator all by itself, and what limits it is
/// its own front pair, behind 47k and 1k. One is a volt here.
///
/// Not in it: the step around zero that such an amplifier has at the lowest
/// currents, for which there are no figures.
pub const Bare = struct {
    /// What comes out of the first amplifier, and out of the second.
    y: [2]V = @splat(@splat(0)),
    before: [2]V = @splat(@splat(0)),
    held: [2]V = @splat(@splat(0)),
    rounds: usize = 0,
    /// The knob takes the resonance's brake away.
    pub const top = 1.0;
    pub const bend = 1.0;
    pub const full = 3.5;
    /// 48 times twice the thermal voltage.
    pub const pair = 48.0 * 2 * 0.02585;
    /// 47k over 27k.
    pub const brake = 47.0 / 27.0;
    /// An amplifier is a little late by itself, which pushes the resonance on,
    /// and enough for a whistle at the end of the knob. How much, and up to
    /// which level, is a guess: nobody has published it.
    pub const push = 0.05;
    const reach = 1.0;
    /// They run on 12.5 volts.
    const rail = 11.5;
    const firm = 8;

    /// The brake, less the push that a loud sound turns into a little more brake.
    fn held_back(d: V, b: V) Law {
        const loud = b * b * all(1.0 / (reach * reach));
        const under = all(1) / (all(1) + loud);
        return .{
            .value = b * (d - all(push) * (all(1) - loud) * under),
            .slope = d - all(push) * (all(1) - loud * (all(4) + loud)) * under * under,
        };
    }
    pub fn tick(f: *Bare, x: V, g: V, c: *const vcf.Control) V {
        const d = all(brake) * (all(1) - c.k);
        var b = f.y[0] + (f.y[0] - f.before[0]);
        var l = f.y[1] + (f.y[1] - f.before[1]);
        f.rounds = 0;
        while (f.rounds < vcf.most) {
            f.rounds += 1;
            const own = held_back(d, b);
            const t1 = w.tanh((x + l + own.value) * all(1.0 / pair));
            const t2 = w.tanh(b * all(1.0 / pair));
            const o1 = past(rail, 0.3, b);
            const o2 = past(rail, 0.3, l);
            const r1 = f.held[0] - g * (t1 * all(pair) + all(firm) * o1.value) - b;
            const r2 = f.held[1] + g * (t2 * all(pair) - all(firm) * o2.value) - l;
            const s1 = g * (all(1) - t1 * t1);
            const s2 = g * (all(1) - t2 * t2);
            const j1 = all(1) + s1 * own.slope + g * all(firm) * o1.slope;
            const j2 = all(1) + g * all(firm) * o2.slope;
            const under = all(1) / (j1 * j2 + s1 * s2);
            const db = (r1 * j2 - s1 * r2) * under;
            const dl = (r2 * j1 + s2 * r1) * under;
            b += db;
            l += dl;
            if (@max(w.largest(db), w.largest(dl)) < vcf.close) break;
        }
        const good = @abs(b) + @abs(l) < all(1e4);
        keep(good, b, &f.y[0], &f.before[0], &f.held[0]);
        keep(good, l, &f.y[1], &f.before[1], &f.held[1]);
        // Both come out upside down.
        return switch (@as(Mode, @fromBackingInt(@intCast(c.mode)))) {
            .low => -f.y[1],
            .band => -f.y[0],
            // It has no jacks for these. They are the sound at the first pair,
            // where all of it meets.
            .high => x + f.y[1] + held_back(d, f.y[0]).value,
            .both => x + held_back(d, f.y[0]).value,
        };
    }
};

/// The filter of a small black and yellow synthesizer of 1978, after the
/// measurements in "A virtual analog model of the EDP Wasp VCF" (Köper, Holters,
/// Esqueda, Parker; DAFx20in22): two CA3080 with a capacitor each, and the
/// inverters of a CD4069 for amplifiers. An inverter only amplifies twenty times
/// and has a soft end above that is not the one below. The curves here are
/// drawn after its transistors as measured there, on 12 volts, solved with
/// everything that hangs on them. One is a volt, counted from where it rests.
///
/// Not in it: the two diodes, which see an eleventh of the band and carry about
/// a hundredth of what the resistors do.
pub const Logic = struct {
    /// What is on the two capacitors, and on the one in the knob's network.
    u: [2]V = @splat(@splat(0)),
    before: V = @splat(0),
    held: [2]V = @splat(@splat(0)),
    slow: V = @splat(0),
    rounds: usize = 0,
    /// The knob never takes all of the brake away, so it does not whistle.
    pub const top = 1.0;
    /// The amplifiers fall a little short, which puts the corner lower.
    pub const bend = 1.0 / @sqrt(gain.sum * gain.hold * gain.hold);
    pub const full = 3.0;
    /// Far beyond its ends the way to the answer is longer.
    pub const rounds_most = 24;
    /// What is left of a quiet sound behind the first inverter, and behind the
    /// other two.
    pub const gain = struct {
        pub const sum: f32 = blk: {
            const x = sum_rest * 0.84 / 5.85;
            break :blk 0.84 / ((1 + x * x) * @sqrt(1 + x * x));
        };
        pub const hold: f32 = 0.93;
    };
    /// A CA3080 behind the divider, with the slope that was measured.
    const pair = 2 * 0.02585 / (0.9408 * 0.01626);
    /// The converters see their inverters rest at half the supply, 0.37 volts
    /// above where an inverter would by itself.
    const rest = 0.37;
    const sum_rest = 0.4411;
    const band_rest = 0.3979;
    const low_rest = -0.61;
    /// 27k and 100 picofarads, in seconds.
    pub const lag = 27e3 * 100e-12;

    /// The first inverter adds everything up against its own 27k.
    fn sum(e: V) Law {
        const x = e * all(0.84);
        const r = @select(f32, x < all(0), all(1.0 / 5.5), all(1.0 / 5.85)) * x;
        const under = all(1) / (all(1) + r * r);
        const root = @sqrt(under);
        return .{ .value = x * root, .slope = all(0.84) * under * root };
    }
    /// The others hand out what is on their capacitor.
    fn hold(u: V) Law {
        const x = u * all(0.93);
        const r = @select(f32, x < all(0), all(1.0 / 5.65), all(1.0 / 6.4)) * x;
        const s = r * r;
        const under = all(1) / (all(1) + s * s);
        const root = @sqrt(@sqrt(under));
        return .{ .value = x * root, .slope = all(0.93) * under * root };
    }
    fn moved(comptime law: fn (V) Law, comptime from: f32, x: V) Law {
        const y = law(x + all(from));
        return .{ .value = y.value - law(all(from)).value, .slope = y.slope };
    }
    /// The brake by the knob: what it is far down, far up, and where between
    /// them it changes, in radians per second.
    pub const Brake = struct { down: V, up: V, corner: V };
    pub fn brake(knob: V) Brake {
        const p = @min(all(1), @max(all(0), knob));
        // In kiloohms: the knob, 1M, 1k and 100k.
        const across = 50.0 + 1000 + 1 + 100;
        const one = all(50) * p + all(1);
        const other = all(50) * (all(1) - p);
        const a1 = (one * other + all(51 * 27)) * all(1100);
        const a0 = (one + all(27)) * all(across) - one * one;
        return .{
            .down = all(27 * across) / a0,
            .up = all(27 * 1100) * other / a1,
            // 0.22 microfarads.
            .corner = a0 / (a1 * all(0.22e-3)),
        };
    }
    /// Nothing gets further than the converters can push it.
    fn within(u: V, comptime at: f32) V {
        return @min(all(11.4 - at), @max(all(-10.8 - at), u));
    }
    pub fn tick(f: *Logic, x: V, g: V, c: *const vcf.Control) V {
        const by = brake(c.k);
        const turn = by.corner * all(0.5 / c.rate);
        const share = turn / (all(1) + turn);
        const settled = f.slow / (all(1) + turn);
        const lead = g * all(2 * lag * gain.hold * c.rate);
        const slope_d = by.up + (by.down - by.up) * share;
        var ub = f.u[0] + (f.u[0] - f.before);
        var ul: V = undefined;
        var b: Law = undefined;
        var l: Law = undefined;
        var h: Law = undefined;
        // More of the band always means more against it, so what is found on one
        // side of the answer bounds the next guess.
        var lowest = all(-10.8 - band_rest);
        var highest = all(11.4 - band_rest);
        ub = @min(highest, @max(lowest, ub));
        f.rounds = 0;
        while (f.rounds < rounds_most) {
            f.rounds += 1;
            b = moved(hold, band_rest, ub);
            const t = w.tanh(b.value * all(1.0 / pair));
            const flow = t * all(pair);
            const ts = (all(1) - t * t) * b.slope;
            ul = within(f.held[1] + g * flow, low_rest);
            l = moved(hold, low_rest, ul);
            // At its end it does not follow any more.
            const free = f.held[1] + g * flow;
            l.slope = @select(f32, free == ul, l.slope, all(0));
            const d = by.up * b.value + (by.down - by.up) * (settled + share * b.value);
            h = moved(sum, sum_rest, -(x + l.value + lead * flow + d));
            const u = w.tanh(h.value * all(1.0 / pair));
            const r = f.held[0] + g * u * all(pair) - ub;
            const back = (l.slope * g + lead) * ts + slope_d * b.slope;
            const step = r / (all(1) + g * (all(1) - u * u) * h.slope * back);
            lowest = @select(f32, r > all(0), ub, lowest);
            highest = @select(f32, r > all(0), highest, ub);
            const next = ub + step;
            const out = @select(f32, next < lowest, all(1), all(0)) + @select(f32, next > highest, all(1), all(0));
            const goal = @select(f32, out > all(0), (lowest + highest) * all(0.5), next);
            const way = goal - ub;
            ub = goal;
            if (w.largest(way) < vcf.close) {
                // Straight lines will do for so small a step.
                b.value += b.slope * way;
                ul += g * ts * way;
                l.value += l.slope * g * ts * way;
                h.value -= h.slope * back * way;
                break;
            }
        }
        const good = @abs(ub) + @abs(ul) + @abs(f.slow) < all(1e4);
        const slow = settled + share * b.value;
        f.slow = @select(f32, good, slow + turn * (b.value - slow), all(0));
        keep(good, ub, &f.u[0], &f.before, &f.held[0]);
        keep(good, ul, &f.u[1], null, &f.held[1]);
        return switch (@as(Mode, @fromBackingInt(@intCast(c.mode)))) {
            // Every inverter turns the sound over.
            .low => -l.value,
            .band => -b.value,
            .high => -h.value,
            .both => -(l.value + h.value),
        };
    }
};

/// The bridge of diodes that Nyle Steiner described in 1974, in the version
/// that Yves Usson drew with four pairs of 1N4148: the sound comes in at the
/// two ends, at the feet of the two capacitors in the middle, or at the foot of
/// the one behind them, and one circuit is three filters. The current through
/// the diodes sets the corner, so a loud sound moves it. One is a volt.
pub const Bridge = struct {
    /// What is across the diodes of the feedback, and the charges.
    a: V = @splat(0),
    b: V = @splat(0),
    over: V = @splat(0),
    held: [3]V = @splat(@splat(0)),
    rounds: usize = 0,
    /// It whistles at 0.79 of the knob. The ends of the string are held by
    /// resistors, so a loud sound opens the diodes further than a quiet one, and
    /// a whistle that is driven hard goes up.
    pub const top = 1.0;
    pub const bend = 1.0 / @sqrt(2.0);
    pub const full = 5.0;
    /// 4.7k over 22k, and 22k more on the knob.
    pub const least = 4.7 / 22.0;
    /// Two 1N4148 in a row.
    const pair = 2 * 1.752 * 0.02585;
    const single = 1.752 * 0.02585;
    /// What leaks through two of them that face each other, over 22k, in volts.
    const leak = 2 * 2.52e-9 * 22e3;
    /// 47k into 1k in front, and as much again behind.
    const down = 1.0 / 48.0;
    const up = 48.0 / (1 + least);
    const rail = 13.0;
    pub const rounds_most = 24;

    /// What flows through a pair: an exponential, until the resistors at the
    /// ends of the string are all that is left.
    fn flow(x: V) Law {
        const far = 5;
        const y = x * all(1.0 / pair);
        const e = w.exp(@min(all(far), @max(all(-30), y)));
        return .{ .value = e * (all(1) + @max(all(0), y - all(far))), .slope = e };
    }
    pub fn tick(f: *Bridge, sound: V, g: V, c: *const vcf.Control) V {
        // The amplifier in front ends there as well.
        const x = (sound - past(rail, 0.5, sound).value) * all(down);
        const mode: Mode = @fromBackingInt(@intCast(c.mode));
        const ends = if (mode == .low or mode == .both) x else all(0);
        const feet = if (mode == .band) x else all(0);
        const foot = if (mode == .high or mode == .both) x else all(0);
        const part = all(1) / (all(least) + @max(all(0), c.k));
        var a = f.a;
        var b = f.b;
        var u = f.over;
        var m: V = undefined;
        f.rounds = 0;
        while (true) {
            // The amplifier hands back the middle, and what its resistor and
            // the two diodes across it add to that.
            const e = w.exp(@min(all(20), @max(all(-20), u * all(1.0 / single))));
            const i = all(1) / e;
            m = u * part + all(leak / 2.0) * (e - i);
            if (f.rounds == rounds_most) break;
            f.rounds += 1;
            const dm = part + all(leak / 2.0 / single) * (e + i);
            const back = m + u + feet;
            const la = flow(a - ends);
            const ma = flow(m - a);
            const bm = flow(b - m);
            const rb = flow(ends - b);
            const r1 = f.held[0] + g * all(pair) * (ma.value - la.value) - (a - back);
            const r2 = f.held[1] + g * all(pair) * (rb.value - bm.value) - (b - back);
            const r3 = f.held[2] + g * all(pair) * (bm.value - ma.value) - (m - foot);
            const d1 = all(1) / (all(1) + g * (ma.slope + la.slope));
            const d2 = all(1) / (all(1) + g * (rb.slope + bm.slope));
            const p1 = g * ma.slope * dm + dm + all(1);
            const p2 = g * bm.slope * dm + dm + all(1);
            const s1 = g * ma.slope * d1;
            const s2 = g * bm.slope * d2;
            const det = dm + g * (bm.slope + ma.slope) * dm - s1 * p1 - s2 * p2;
            const reach = all(4 * pair);
            // The two diodes only count from here on, and then for a lot.
            const wide = @max(all(0.3), @abs(u) + all(2 * single));
            const du = @max(-wide, @min(wide, u + (r3 + s1 * r1 + s2 * r2) / @max(all(0.02), det))) - u;
            const da = @max(-reach, @min(reach, (r1 + p1 * du) * d1));
            const db = @max(-reach, @min(reach, (r2 + p2 * du) * d2));
            a += da;
            b += db;
            u += du;
            // All of it is far smaller than a volt, and the last step is
            // taken before this ends.
            if (@max(w.largest(du), @max(w.largest(da), w.largest(db))) < vcf.close * 0.2) {
                m += dm * du;
                break;
            }
        }
        const good = @abs(a) + @abs(b) + @abs(m) + @abs(u) < all(1e4);
        f.a = @select(f32, good, a, all(0));
        f.b = @select(f32, good, b, all(0));
        f.over = @select(f32, good, u, all(0));
        const back = m + u + feet;
        for (&f.held, [3]V{ a - back, b - back, m - foot }) |*held, q| held.* = @select(f32, good, q + q - held.*, all(0));
        const y = (m + u) * all(up);
        return @select(f32, good, y - past(rail, 0.5, y).value, all(0));
    }
};
