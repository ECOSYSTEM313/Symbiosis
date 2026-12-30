//! The filters of Sequential's synthesizers, for eight voices at once. Both of
//! these chips hold four cells, and whoever builds an instrument wires them up:
//! each cell is a capacitor that a controlled current charges until its voltage
//! is the opposite of what comes in. With the sound at the foot of the
//! capacitor, the same cell lets the high tones through instead. A fifth
//! amplifier brings back what comes out at the end, and it is the first one to
//! give way.
const std = @import("std");
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const V = w.V;
const all = w.all;
const Four = vcf.Four;

/// Where the sound is taken out, or how the cells are wired.
pub const Mode = enum { low24, low18, low12, low6, band, high };
const Way = enum { low, high };
/// A curve at one point: how high it is, and how steep.
pub const Law = struct { value: V, slope: V };

/// Two straight lines with a soft corner between them: nothing below the edge,
/// and all of what is above it. Written so that nothing gets lost far from it.
pub fn edge(x: V, comptime soft: f32) Law {
    const root = @sqrt(x * x + all(soft * soft));
    return .{ .value = @max(all(0), x) + all(0.5 * soft * soft) / (root + @abs(x)), .slope = all(0.5) + all(0.5) * x / root };
}

/// What such a corner does at rest, where nothing should happen yet. Rounded in
/// the same way, so that silence stays silent.
pub fn Rest(comptime far: f32, comptime width: f32) type {
    const root = @sqrt(far * far + width * width);
    return struct {
        const soft = width;
        pub const value = 0.5 * width * width / (root + far);
        const slope = 0.5 * width * width / (root * (root + far));
    };
}

/// Dave Rossum's SSM2040, which the first Prophet-5 has. One is a volt here.
/// Each cell is a bare differential pair that sees a fiftieth of the sound, as
/// in the data sheet of its successor, the SSI2140. Behind it stands a follower
/// that can give much more current than it can take, so it gives way at one
/// volt, on one side. As every cell turns the sound upside down, the next one
/// does it to the other side.
pub const Ssm2040 = Cells(struct {
    /// 10k from the sound and 10k from the output, onto 200 ohms, over twice
    /// the thermal voltage.
    const pair = 0.01923 / (2 * 0.02585);
    pub fn law(u: V) Law {
        const t = w.tanh(u * all(pair));
        return .{ .value = t * all(1.0 / pair), .slope = all(1) - t * t };
    }
    /// Fitted to the distortion on the sheet: 0.04 % for a sine that peaks at
    /// 0.27 volts, 0.15 % at 0.62, and 1 % at 0.87.
    const rail = 1.0;
    const rest = Rest(rail, 0.04);
    pub fn over(v: V) Law {
        const e = edge(all(-rail) - v, rest.soft);
        return .{ .value = all(rest.value) - e.value - v * all(rest.slope), .slope = e.slope - all(rest.slope) };
    }
    pub const top_rail = rail;
    /// Its fifth amplifier sees a seventeenth of the output.
    pub const limit = 17 * 2 * 0.02585;
    pub const full = 0.5;
}, false);

/// Doug Curtis' CEM3320, which came with the third Prophet-5.
pub const Cem3320 = Cells(Curtis, false);
/// The filter of Oberheim's Xpander and Matrix-12: four cells in a row, and an
/// amplifier that adds up some of what stands before and behind each of them.
/// Their resonance comes from behind the last cell, whatever is taken out. The
/// cells here are Curtis' ones, and the parts of each shape are the ideal ones,
/// not those of the resistors in the instrument.
pub const Poles = Cells(Curtis, true);

/// How much of what goes into the first cell, and of what comes out of each, is
/// in the sum. With one cell as L, a shape is that polynomial of L: 1 - L is a
/// highpass, and 1 - 2L turns the phase without changing the level.
pub const Shape = struct { name: []const u8, mix: [5]f32 };
pub const shapes = [_]Shape{
    .{ .name = "LP 6", .mix = .{ 0, 1, 0, 0, 0 } },
    .{ .name = "LP 12", .mix = .{ 0, 0, 1, 0, 0 } },
    .{ .name = "LP 18", .mix = .{ 0, 0, 0, 1, 0 } },
    .{ .name = "LP 24", .mix = .{ 0, 0, 0, 0, 1 } },
    .{ .name = "HP 6", .mix = .{ 1, -1, 0, 0, 0 } },
    .{ .name = "HP 12", .mix = .{ 1, -2, 1, 0, 0 } },
    .{ .name = "HP 18", .mix = .{ 1, -3, 3, -1, 0 } },
    .{ .name = "BP 12", .mix = .{ 0, 1, -1, 0, 0 } },
    .{ .name = "BP 24", .mix = .{ 0, 0, 1, -2, 1 } },
    .{ .name = "HP12+LP6", .mix = .{ 0, 1, -2, 1, 0 } },
    .{ .name = "HP18+LP6", .mix = .{ 0, 1, -3, 3, -1 } },
    .{ .name = "Notch", .mix = .{ 1, -2, 2, 0, 0 } },
    .{ .name = "Phase", .mix = .{ 1, -6, 12, -8, 0 } },
    .{ .name = "Notch+LP6", .mix = .{ 0, 1, -2, 2, 0 } },
    .{ .name = "Phase+LP6", .mix = .{ 0, 1, -6, 12, -8 } },
};
pub const shape_names = blk: {
    var names: [shapes.len][]const u8 = undefined;
    for (&names, shapes) |*n, s| n.* = s.name;
    break :blk names;
};

/// One is 5.7 volts here: what the current that flows at rest makes at 91
/// kilohms. A cell gives this current minus what comes in, and that cannot get
/// below nothing. So it is a straight line up to there, where the voltage cannot
/// rise any faster.
const Curtis = struct {
    const corner = Rest(1, 0.05);
    pub fn law(u: V) Law {
        const x = u + all(1);
        const root = @sqrt(x * x + all(corner.soft * corner.soft));
        return .{ .value = @max(all(-1), u) + (all(0.5 * corner.soft * corner.soft) / (root + @abs(x)) - all(corner.value)), .slope = all(0.5) + all(0.5) * x / root };
    }
    /// The outputs swing by six volts to both sides.
    const rail = 1.05;
    const rest = Rest(rail, 0.08);
    pub fn over(v: V) Law {
        const e = edge(@abs(v) - all(rail), rest.soft);
        const far = e.value - all(rest.value);
        return .{ .value = @select(f32, v < all(0), -far, far) - v * all(rest.slope), .slope = e.slope - all(rest.slope) };
    }
    pub const top_rail = rail;
    /// 51k onto 3.6k, over twice the thermal voltage.
    pub const limit = 0.1376;
    pub const full = 0.14;
};

fn Cells(comptime Chip: type, comptime summed: bool) type {
    return struct {
        s: vcf.Charges = .{},
        /// How far the four capacitors of each voice are from what is printed on
        /// them.
        skew: Four = @splat(@splat(1)),
        /// How much of the sound the fifth amplifier does not bring back. With
        /// all of it the bass stays, however high the resonance is.
        bass: f32 = 0,
        /// It whistles at 4 of these.
        pub const top = 4.4;
        pub const bend = 1.0;
        /// A full sound at the jack, in what the circuit counts in.
        pub const full = Chip.full;
        /// How much harder a follower pulls back than its cell pushes.
        const firm = 8;
        const Self = @This();

        /// The cutoff is where it whistles, in all of the modes.
        pub fn tick(f: *Self, x: V, g: V, c: *const vcf.Control) V {
            if (summed) return f.sum(x, g, c.k, &shapes[c.mode].mix);
            const mode: Mode = @fromBackingInt(@intCast(c.mode));
            return switch (mode) {
                .low24, .low18, .low12, .low6 => blk: {
                    _ = f.run(@splat(.low), x, g, c.k);
                    const y = &f.s.y;
                    break :blk switch (mode) {
                        .low24 => y[3],
                        .low18 => -y[2],
                        .low12 => y[1],
                        else => -y[0],
                    };
                },
                // Its resonance comes in with the sound, so that it stays in the
                // middle. A quarter of the middle is left by four poles.
                .band => blk: {
                    _ = f.run(.{ .high, .high, .low, .low }, held(x), g, c.k);
                    break :blk f.s.y[3] * all(4);
                },
                // Four capacitors in a row turn the phase so far that it
                // whistles 2.414 times as high as they begin, and sooner.
                .high => f.run(@splat(.high), held(x), g * all(0.41421), c.k * all(3.3137 / 4.0)),
            };
        }
        fn sum(f: *Self, x: V, g: V, k: V, mix: *const [5]f32) V {
            const end = f.run(@splat(.low), x, g, k);
            // What went into the first cell, with the resonance in it. Every
            // cell turns the sound over, so every other one is turned back.
            const in = x - k * all(Chip.limit) * w.tanh((end - x * all(f.bass)) * all(1.0 / Chip.limit));
            const y = &f.s.y;
            return in * all(mix[0]) - y[0] * all(mix[1]) + y[1] * all(mix[2]) - y[2] * all(mix[3]) + y[3] * all(mix[4]);
        }
        /// What reaches the foot of a capacitor has been through an amplifier
        /// with the same ends.
        fn held(x: V) V {
            const rest = Rest(Chip.top_rail, 0.08);
            const far = edge(@abs(x) - all(Chip.top_rail), rest.soft).value - all(rest.value);
            return @select(f32, x < all(0), x + far, x - far);
        }
        /// Tells the voltage behind the last cell.
        fn run(f: *Self, comptime ways: [4]Way, x: V, g: V, k: V) V {
            // Where the feedback does not go into the first cell itself, but
            // comes with the sound.
            const front = ways[0] == .high and ways[3] == .low;
            const sign: f32 = if (front) 1 else -1;
            const part = if (ways[0] == .low) x * all(f.bass) else all(0);
            const most = k * all(sign * Chip.limit);
            var y = f.s.guess();
            f.s.rounds = 0;
            while (f.s.rounds < vcf.most) {
                var end = y[3];
                if (ways[3] == .high) end += x + y[0] + y[1] + y[2];
                const t = w.tanh((end - part) * all(1.0 / Chip.limit));
                const back = most * t;
                const pull = k * all(sign) * (all(1) - t * t);
                var r: Four = undefined;
                var q: Four = undefined;
                var lead: Four = undefined;
                var first: V = undefined;
                var before = if (front) x + back else x;
                inline for (ways, 0..) |way, i| {
                    const v = if (way == .low) y[i] else before + y[i];
                    var u = if (way == .low) before + v else v;
                    if (i == 0 and !front) u += back;
                    const law = Chip.law(u);
                    const over = Chip.over(v);
                    const pace = g * f.skew[i];
                    const own = pace * law.slope;
                    r[i] = f.s.held[i] - pace * (law.value + all(firm) * over.value) - y[i];
                    q[i] = all(1) / (all(1) + own + pace * all(firm) * over.slope);
                    lead[i] = if (way == .low) -own else all(1);
                    if (i == 0) first = own;
                    before = v;
                }
                var by = vcf.solve(r, q, lead, if (front) -pull else first * pull);
                // The voltage on a capacitor is what lies between its two ends.
                const last = by[3];
                inline for (.{ 3, 2, 1, 0 }) |i| if (ways[i] == .high) {
                    by[i] -= if (i > 0) by[i - 1] else if (front) pull * last else all(0);
                };
                if (f.s.move(&y, by)) break;
            }
            f.s.keep(&y);
            const now = &f.s.y;
            return if (ways[3] == .high) x + now[0] + now[1] + now[2] + now[3] else now[3];
        }
    };
}

/// The filter of Oberheim's synthesizer expander module, from its schematics:
/// an amplifier that adds everything up, and two CA3080s with a capacitor each.
/// What comes out of the first capacitor takes the resonance away, through a
/// knob. When the knob takes nothing any more, two diodes still do once it gets
/// loud. So it sings, but does not whistle. One is a volt here.
pub const Sem = struct {
    band: V = @splat(0),
    low: V = @splat(0),
    past: V = @splat(0),
    held: [2]V = @splat(@splat(0)),
    rounds: usize = 0,
    /// The resonance is where the knob is.
    pub const top = 1.0;
    pub const bend = 1.0;
    pub const outs = 3;
    /// Low, band and high, all of them at once.
    pub const Out = [outs]V;
    /// A sound of ten volts from top to bottom comes in over 220k, and 100k
    /// lead back.
    pub const full = 5.0 * 100.0 / 220.0;
    /// 100k onto 220 ohms, over twice the thermal voltage.
    const pair = 220.0 / 100220.0 / (2 * 0.02585);
    /// Where an amplifier ends that runs on fifteen volts.
    const rail = 13.0;
    /// 10 picofarads beside 100k, in seconds. They keep it quiet far up.
    const lag = 1e-6;

    fn ends(v: V) Law {
        const e = edge(@abs(v) - all(rail), 1);
        const far = e.value - all(Rest(rail, 1).value);
        return .{ .value = @select(f32, v < all(0), v + far, v - far), .slope = all(1) - e.slope };
    }
    /// What the knob takes away, from its slider over 33k into the amplifier.
    pub fn damping(knob: V) V {
        const p = all(1) - @min(all(1), @max(all(0), knob));
        return p * all(100) / (all(33) + all(50) * p * (all(1) - p));
    }
    /// What the diodes take away, behind 47k and 10k and before 100k. This is
    /// close to the solution for two 1N4148.
    fn diodes(b: V) Law {
        const s = b * b;
        const under = all(1) / (s + all(10));
        return .{ .value = all(0.1394) * b * s * under, .slope = all(0.1394) * s * (s + all(30)) * under * under };
    }
    pub fn tick(f: *Sem, sound: V, g: V, c: *const vcf.Control) Out {
        // Whatever plays into it ends there as well.
        const x = ends(sound).value;
        const d = damping(c.k);
        const lead = g * all(2 * lag * c.rate);
        var b = f.band + (f.band - f.past);
        var y: Out = undefined;
        f.rounds = 0;
        while (true) {
            const t = w.tanh(b * all(pair));
            const flow = t * all(1.0 / pair);
            const slope = all(1) - t * t;
            const more = diodes(b);
            const low = f.held[1] + g * flow;
            const sum = x - low - lead * flow - d * b - more.value;
            const high = ends(sum);
            y = .{ low, b, high.value };
            if (f.rounds == vcf.most) break;
            f.rounds += 1;
            const u = w.tanh(high.value * all(pair));
            const r = f.held[0] + g * u * all(1.0 / pair) - b;
            const turn = high.slope * ((g + lead) * slope + d + more.slope);
            const step = r / (all(1) + g * (all(1) - u * u) * turn);
            b += step;
            // The last step is so small that straight lines will do.
            if (w.largest(step) < vcf.close) {
                y = .{ low + g * slope * step, b, high.value - turn * step };
                break;
            }
        }
        const good = @abs(b) + @abs(y[0]) < all(1e4);
        f.past = @select(f32, good, f.band, all(0));
        inline for (.{ &f.band, &f.low }, .{ b, y[0] }, &f.held) |now, new, *held| {
            now.* = @select(f32, good, new, all(0));
            held.* = @select(f32, good, now.* + now.* - held.*, all(0));
        }
        return y;
    }
};
