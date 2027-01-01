//! The filters of four kinds of synthesizers, for eight voices at once. Each
//! capacitor follows its own current, the trapezoidal rule adds the currents
//! up, and Newton's method solves all of them together with the feedback. So
//! the resonance has no delay, and sits where the knob says.
const std = @import("std");
const w = @import("wide.zig");
const Band = @import("decimate.zig").Band;
const V = w.V;
const all = w.all;
pub const Four = [4]V;
/// Rounds of Newton's method at the most. Two or three are common.
pub const most = 12;
pub const close = 1e-4;

/// Everything that stays the same for one frame.
pub const Control = struct {
    /// Feedback around the filter, for each voice.
    k: V = @splat(0),
    /// Which of its outputs, or which version of the circuit.
    mode: u8 = 0,
    /// The inner rate.
    rate: f32,
};
/// Steps for four capacitors in a row, each fed by the one before it, and the
/// first one by the last. `q` is what a capacitor takes of what arrives, `lead`
/// how much of a step hands itself on to the next, `back` what the last one's
/// step takes from the first.
pub fn solve(r: Four, q: Four, lead: Four, back: V) Four {
    var p: Four = undefined;
    var c: Four = undefined;
    p[0] = r[0] * q[0];
    c[0] = back * q[0];
    for (1..4) |i| {
        p[i] = (r[i] + lead[i] * p[i - 1]) * q[i];
        c[i] = lead[i] * c[i - 1] * q[i];
    }
    const last = p[3] / (all(1) + c[3]);
    return .{ p[0] - c[0] * last, p[1] - c[1] * last, p[2] - c[2] * last, last };
}
/// Voltages on four capacitors.
pub const Charges = struct {
    y: Four = @splat(@splat(0)),
    past: Four = @splat(@splat(0)),
    /// Plus what half a sample of the current adds.
    held: Four = @splat(@splat(0)),
    rounds: usize = 0,

    /// The straight line through the last two samples is a good first guess.
    pub fn guess(s: *const Charges) Four {
        var y: Four = undefined;
        for (&y, s.y, s.past) |*a, b, c| a.* = b + (b - c);
        return y;
    }
    /// Takes a step, and tells whether that was the last one that matters.
    pub fn move(s: *Charges, y: *Four, by: Four) bool {
        s.rounds += 1;
        var far: f32 = 0;
        for (y, by) |*a, b| {
            a.* += b;
            far = @max(far, w.largest(b));
        }
        return far < close;
    }
    pub fn keep(s: *Charges, y: *Four) void {
        for (y, &s.y, &s.past, &s.held) |*new, *old, *before, *held| {
            // A voice that went wrong starts again.
            const good = @abs(new.*) < all(1e4);
            const v = @select(f32, good, new.*, all(0));
            held.* = @select(f32, good, v + v - held.*, all(0));
            before.* = @select(f32, good, old.*, all(0));
            old.* = v;
        }
    }
};

/// Roland's IR3109 and its relatives: each amplifier compares its input with
/// the voltage on its capacitor. One volt here is where a stage starts to give
/// way. The feedback is limited long before that, so the whistle stays in tune.
pub const Stages = struct {
    // Relative to the stock circuit. The two channels share a voice profile.
    divider: V = @splat(1),
    inverse_cap: V = @splat(1),
    inverse_product: V = @splat(1),
    s: Charges = .{},
    pub const Mode = enum { low24, low12, band, high24 };
    /// The top of the resonance slider is a little above where it whistles.
    pub const top = 4.4;
    pub const bend = 1.0;
    const limit = 0.16;
    pub fn tick(f: *Stages, x: V, g: V, c: *const Control) V {
        // Scaling the differential input by d and the current by 1/d
        // preserves small-signal gain. Capacitance scales the integrator.
        const step = g * f.inverse_cap;
        const reach = g * f.inverse_product;
        var y = f.s.guess();
        f.s.rounds = 0;
        const k = c.k;
        while (f.s.rounds < most) {
            const back = w.tanh(y[3] * all(1.0 / limit));
            const from = Four{ x - k * all(limit) * back, y[0], y[1], y[2] };
            var r: Four = undefined;
            var q: Four = undefined;
            var lead: Four = undefined;
            for (0..4) |i| {
                const t = w.tanh((from[i] - y[i]) * f.divider);
                lead[i] = step * (all(1) - t * t);
                q[i] = all(1) / (all(1) + lead[i]);
                r[i] = f.s.held[i] + reach * t - y[i];
            }
            if (f.s.move(&y, solve(r, q, lead, lead[0] * k * (all(1) - back * back)))) break;
        }
        f.s.keep(&y);
        const in = x - k * all(limit) * w.tanh(f.s.y[3] * all(1.0 / limit));
        const v = &f.s.y;
        return switch (@as(Mode, @fromBackingInt(@intCast(c.mode)))) {
            .low24 => v[3],
            .low12 => v[1],
            .band => (v[0] - v[1]) * all(2),
            .high24 => in - all(4) * (v[0] + v[2]) + all(6) * v[1] + v[3],
        };
    }
};

/// Moog's ladder: the current through each pair of transistors follows the
/// voltage below it, and what flows on is what the voltage above allows. The
/// resonance goes back from the top, wherever the sound is taken out.
pub const Ladder = Rungs(false);
/// The same in the 904A of the modular system. There the last pair, which hands
/// the sound out, is as easily overrun as the ladder itself, and the resonance
/// comes from behind it.
pub const Ladder904 = Rungs(true);
fn Rungs(comptime paired: bool) type {
    return struct {
        s: Charges = .{},
        /// How far the four capacitors of each voice are from what is printed on
        /// them.
        skew: Four = @splat(@splat(1)),
        /// How much of the sound comes in once more with the resonance, which
        /// otherwise takes the bass away.
        bass: f32 = 0,
        pub const Mode = enum { low24, low18, low12, low6 };
        pub const top = 4.4;
        pub const bend = 1.0;
        const Self = @This();
        pub fn tick(f: *Self, sound: V, g: V, c: *const Control) V {
            var y = f.s.guess();
            f.s.rounds = 0;
            const k = c.k;
            const x = sound + sound * all(f.bass) * k;
            while (f.s.rounds < most) {
                const end = if (paired) w.tanh(y[3]) else y[3];
                const in = w.tanh(x - k * end);
                var r: Four = undefined;
                var q: Four = undefined;
                var lead: Four = undefined;
                var below = in;
                var slope = all(0);
                for (0..4) |i| {
                    const own = g * f.skew[i];
                    const t = w.tanh(y[i]);
                    const pull = all(1) - t * t;
                    r[i] = f.s.held[i] + own * (below - t) - y[i];
                    q[i] = all(1) / (all(1) + own * pull);
                    lead[i] = own * slope;
                    below = t;
                    slope = pull;
                }
                const back = g * f.skew[0] * k * (all(1) - in * in);
                if (f.s.move(&y, solve(r, q, lead, if (paired) back * (all(1) - end * end) else back))) break;
            }
            f.s.keep(&y);
            const out = f.s.y[
                switch (@as(Mode, @fromBackingInt(@intCast(c.mode)))) {
                    .low24 => 3,
                    .low18 => 2,
                    .low12 => 1,
                    .low6 => 0,
                }
            ];
            return if (paired) w.tanh(out) else out;
        }
    };
}

/// The TB-303's ladder of diodes. Every rung pulls on the ones beside it, and
/// by default the lowest capacitor is half the others, which gives the four
/// poles that Tim Stinchcombe published. The coupling capacitors around it are
/// reduced to the ones that can be heard: they thin out the bass, and keep the
/// resonance away from it.
pub const Diodes = struct {
    /// C of each upper rung / C of the first. Scales both the charging
    /// current term and its derivatives in the implicit solve.
    first_ratio: f32 = 2,
    s: Charges = .{},
    node: w.Pole = .{},
    couple: w.Pole = .{},
    way: [2]w.Pole = @splat(.{}),
    /// By his count, what comes back is 18.7 times the knob. It takes 17 to
    /// whistle, and more where the capacitors are in the way. So it only does
    /// above some 1700 Hz.
    pub const top = 18.7;
    /// The rungs are slower than the resonance by the square root of two.
    pub const bend = std.math.sqrt1_2;
    /// Corners in radians per second.
    const near = 578.1;
    const under = 109.9;
    const far = 97.5;
    pub fn tick(f: *Diodes, sound: V, g: V, c: *const Control) V {
        const a = @tan(near / 2.0 / c.rate);
        const b = @tan(far / 2.0 / c.rate);
        const rise = f.node.high(sound, a);
        const x = f.couple.high(all(1.06) * (rise + (sound - rise) * all(under / near)), b);
        // The way back is a straight line for this sample: a share of the
        // output, minus what the two capacitors hold.
        const pass = 1 / ((1 + a) * (1 + b));
        const kept = all(pass) * f.way[0].charge + all(1 / (1 + b)) * f.way[1].charge;
        const k = c.k * all(pass);
        const lift = x + c.k * kept;
        var y = f.s.guess();
        f.s.rounds = 0;
        const first = all(f.first_ratio);
        const g0 = g * first;
        while (f.s.rounds < most) {
            const in = w.tanh(lift - k * y[3]);
            const t = Four{ w.tanh(y[0] - y[1]), w.tanh(y[1] - y[2]), w.tanh(y[2] - y[3]), w.tanh(y[3]) };
            var d: Four = undefined;
            for (&d, t) |*u, v| u.* = g * (all(1) - v * v);
            const r = Four{
                f.s.held[0] + g0 * (in - t[0]) - y[0],
                f.s.held[1] + g * (t[0] - t[1]) - y[1],
                f.s.held[2] + g * (t[1] - t[2]) - y[2],
                f.s.held[3] + g * (t[2] - t[3]) - y[3],
            };
            // Each step is a number, plus a share of the next one, minus a
            // share of the last one.
            const q0 = all(1) / (all(1) + first * d[0]);
            const p0 = r[0] * q0;
            const n0 = first * d[0] * q0;
            const e0 = g0 * k * (all(1) - in * in) * q0;
            const q1 = all(1) / (all(1) + d[0] + d[1] - d[0] * n0);
            const p1 = (r[1] + d[0] * p0) * q1;
            const n1 = d[1] * q1;
            const e1 = d[0] * e0 * q1;
            const q2 = all(1) / (all(1) + d[1] + d[2] - d[1] * n1);
            const p2 = (r[2] + d[1] * p1) * q2;
            const n2 = (d[2] - d[1] * e1) * q2;
            const z = (r[3] + d[2] * p2) / (all(1) + d[2] + d[3] - d[2] * n2);
            const s2 = p2 + n2 * z;
            const s1 = p1 + n1 * s2 - e1 * z;
            if (f.s.move(&y, .{ p0 + n0 * s1 - e0 * z, s1, s2, z })) break;
        }
        f.s.keep(&y);
        _ = f.way[1].high(f.way[0].high(f.s.y[3], a), b);
        return f.s.y[3];
    }
};

/// Korg's MS-10 and MS-20 in both versions, with the values from Tim
/// Stinchcombe's study. Two capacitors, and an amplifier that lifts the foot of
/// the first one. For the highpass the sound enters at the foot of the second.
///
/// The early one holds Korg's own chip, whose resistors are two transistors
/// upside down. They let more through one way than the other. Its amplifier
/// limits everything with two diodes. The later one has transconductance
/// amplifiers, and six diodes that only the resonance meets.
pub const Sallen = struct {
    /// What the two capacitors hold, now and a sample ago.
    q: [2]V = @splat(@splat(0)),
    past: [2]V = @splat(@splat(0)),
    held: [2]V = @splat(@splat(0)),
    /// The voltage at the foot of the second one.
    foot: V = @splat(0),
    rounds: usize = 0,
    pub const Mode = enum { low, high, late_low, late_high };
    pub const bend = 1.0;
    /// 1 + 270k/4.7k, a little more from the buffer, divided by 5.6k and 220.
    pub const top = 58.4 * 1.1 / 26.5;
    pub const late_top = 4.03 / 1.82;
    /// Volts per unit: the early one counts in thermal voltages.
    const early_unit = 0.02585;
    const late_unit = 2.4;
    /// How loud a sound is where the diodes begin to conduct.
    pub const early_reference = 0.0086 / early_unit;
    pub const late_reference = 0.525 / late_unit;
    /// Reverse over forward gain of the 2SC1623.
    const lean = 4.21 / 206.7;

    const Law = struct { value: V, slope: V };
    fn early(v: V) Law {
        const e = w.exp(@min(all(20), @max(all(-20), v)));
        const under = all(1) / (e + all(lean));
        return .{ .value = (e - all(1)) * under * all(1 + lean), .slope = e * under * under * all((1 + lean) * (1 + lean)) };
    }
    fn late(v: V) Law {
        const t = w.tanh(v);
        return .{ .value = t, .slope = all(1) - t * t };
    }
    const Limits = struct {
        /// An amplifier with diodes across the resistor that sets its gain, for
        /// what goes in, as a multiple of the unit. Its gain counts as one.
        fn Table(comptime unit: f64, comptime ground: f64, comptime across: f64, comptime row: f64) type {
            return struct {
                /// Points of the curve. They lie closest where the diodes begin.
                const count = 96;
                const middle = 0.5;
                const Piece = @Vector(4, f32);
                var pieces: [count - 1]Piece = undefined;
                var filled = false;
                fn fill() void {
                    if (filled) return;
                    const drop = 1.752 * 0.02585 * row;
                    // Even at rest, the diodes let a little through.
                    const gain = 1 + 1 / ground / (1 / across + 2 * 2.52e-9 / drop);
                    var points: [count][2]f64 = undefined;
                    for (&points, 0..) |*p, i| {
                        const t = @as(f64, @floatFromInt(i)) / count;
                        const x = middle * t / (1 - t);
                        // The current through the lower resistor also flows
                        // through the upper one or the diodes.
                        const amps = x * unit / ground;
                        var low: f64 = 0;
                        var high = amps * across;
                        for (0..80) |_| {
                            const v = (low + high) / 2;
                            if (v / across + 2 * 2.52e-9 * std.math.sinh(@min(v / drop, 300)) > amps) high = v else low = v;
                        }
                        const v = (low + high) / 2;
                        const conducts = 1 / across + 2 * 2.52e-9 / drop * std.math.cosh(@min(v / drop, 300));
                        const way = middle / ((1 - t) * (1 - t)) / count;
                        p.* = .{ (x + v / unit) / gain, (1 + 1 / ground / conducts) / gain * way };
                    }
                    for (&pieces, 0..) |*p, i| {
                        const a = points[i];
                        const b = points[i + 1];
                        const d = b[0] - a[0];
                        p.* = .{ @floatCast(a[0]), @floatCast(a[1]), @floatCast(3 * d - 2 * a[1] - b[1]), @floatCast(a[1] + b[1] - 2 * d) };
                    }
                    filled = true;
                }
                fn at(v: V) Law {
                    const x = @abs(v);
                    const under = all(1) / (x + all(middle));
                    const place = @min(all(count - 1.01), x * under * all(count));
                    const index: @Vector(w.lanes, u32) = @intFromFloat(place);
                    const t = place - @as(V, @floatFromInt(index));
                    var c: [4]V = undefined;
                    inline for (0..w.lanes) |i| {
                        const p = pieces[index[i]];
                        inline for (0..4) |n| c[n][i] = p[n];
                    }
                    const value = c[0] + t * (c[1] + t * (c[2] + t * c[3]));
                    const slope = c[1] + t * (all(2) * c[2] + t * all(3) * c[3]);
                    return .{ .value = @select(f32, v < all(0), -value, value), .slope = slope * all(count * middle) * under * under };
                }
            };
        }
        const first = Table(early_unit, 4.7e3, 270e3, 1);
        const second = Table(late_unit, 3.3e3, 10e3, 3);
    };
    /// Main thread, before the first use.
    pub fn prepare() void {
        Limits.first.fill();
        Limits.second.fill();
    }
    pub fn tick(f: *Sallen, x: V, g: V, c: *const Control) V {
        const mode: Mode = @fromBackingInt(@intCast(c.mode));
        return switch (mode) {
            inline else => |now| f.run(now == .late_low or now == .late_high, now == .high or now == .late_high, x, g, c.k),
        };
    }
    fn run(f: *Sallen, comptime is_late: bool, comptime high: bool, x: V, g: V, k: V) V {
        const law = if (is_late) late else early;
        const limit = if (is_late) Limits.second.at else Limits.first.at;
        // The second stage draws current out of the first, unless there is a buffer.
        const load = all(if (is_late) 0 else 1.0 / 3.0);
        const in = if (high) all(0) else x;
        const foot = if (high) x else all(0);
        var a = f.q[0] + (f.q[0] - f.past[0]);
        var b = f.q[1] + (f.q[1] - f.past[1]);
        var amp: Law = undefined;
        f.rounds = 0;
        while (true) {
            const y = b + foot;
            amp = limit(y);
            if (f.rounds == most) break;
            f.rounds += 1;
            const lift = k * amp.slope;
            const v = a + k * amp.value;
            const one = law(in - v);
            const two = law(v - y);
            const r1 = f.held[0] + g * (one.value - load * two.value) - a;
            const r2 = f.held[1] + g * two.value - b;
            const s1 = g * one.slope;
            const s2 = g * two.slope;
            const j11 = all(1) + s1 + load * s2;
            const j12 = s1 * lift + load * s2 * (lift - all(1));
            const j22 = all(1) - s2 * (lift - all(1));
            // The feedback pushes, so this can come close to nothing for a moment.
            const det = @max(all(0.05), j11 * j22 + s2 * j12);
            // No step is longer than what the laws can be trusted for.
            const reach = all(4);
            const da = @max(-reach, @min(reach, (r1 * j22 - r2 * j12) / det));
            const db = @max(-reach, @min(reach, (r2 * j11 + r1 * s2) / det));
            a += da;
            b += db;
            if (@max(w.largest(da), w.largest(db)) < close) {
                amp = limit(b + foot);
                break;
            }
        }
        for ([_]*V{ &a, &b }, &f.q, &f.past, &f.held) |new, *old, *before, *held| {
            const good = @abs(new.*) < all(1e4);
            const v = @select(f32, good, new.*, all(0));
            held.* = @select(f32, good, v + v - held.*, all(0));
            before.* = @select(f32, good, old.*, all(0));
            old.* = v;
        }
        // The later one is heard before the diodes.
        return if (is_late) f.q[1] + foot else amp.value;
    }
};

/// A filter at twice the rate or more, and back. The knob for the drive says how
/// far the sound goes into the circuit. Some give several sounds at once.
pub fn Bank(comptime Core: type) type {
    const outs = if (@hasDecl(Core, "outs")) Core.outs else 1;
    return struct {
        core: Core = .{},
        up: Band(V, 8, 0.0833) = .{},
        up2: Band(V, 4, 0.29) = .{},
        down: [outs]Band(V, 8, 0.0833) = @splat(.{}),
        down2: [outs]Band(V, 4, 0.29) = @splat(.{}),
        /// The tuning where the last frame ended.
        g: V = @splat(-1),
        const Self = @This();
        const Out = if (outs == 1) V else [outs]V;
        fn half(bands: anytype, a: Out, b: Out) Out {
            if (outs == 1) return bands[0].tick(a, b);
            var y: Out = undefined;
            for (&y, bands, a, b) |*to, *band, p, q| to.* = band.tick(p, q);
            return y;
        }
        /// How often the inner rate goes into the outer one.
        pub fn over(rate: f32) usize {
            return if (rate < 64000) 2 else 1;
        }
        /// One frame. `hz` is the cutoff of each voice.
        pub fn tick(b: *Self, x: V, hz: V, c: *const Control, times: usize) Out {
            const goal = w.tune(@max(all(4), hz), c.rate) * all(Core.bend);
            if (b.g[0] < 0) b.g = goal;
            const from = b.g;
            const step = (goal - from) / all(@floatFromInt(times));
            b.g = goal;
            switch (times) {
                1 => return b.core.tick(x, goal, c),
                2 => {
                    const in = b.up.up(x);
                    const one = b.core.tick(in[0], from + step, c);
                    return half(&b.down, one, b.core.tick(in[1], goal, c));
                },
                else => {
                    const parts = b.up.up(x);
                    var y: [2]Out = undefined;
                    var g = from;
                    for (&y, parts) |*out, h| {
                        const in = b.up2.up(h);
                        g += step;
                        const one = b.core.tick(in[0], g, c);
                        g += step;
                        out.* = half(&b.down2, one, b.core.tick(in[1], g, c));
                    }
                    return half(&b.down, y[0], y[1]);
                },
            }
        }
    };
}
