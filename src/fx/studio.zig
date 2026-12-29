//! What stands in a studio, as circuits: tubes, transistors and amplifiers with their
//! load lines, the iron core of a transformer, and tape. What a circuit does without
//! time is worked out once, when it is made, by solving it at every input. What it
//! remembers, the capacitors and the core, runs along.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;

/// How an amplifier stage is built.
pub const Circuit = enum {
    triode,
    pentode,
    class_a,
    germanium,
    jfet,
    opamp,
    push_pull,
    class_ab,
    discrete,
    cascode,
    class_a_1073,
    doa_2520,
    varimu,
    pub const names = [_][]const u8{
        "Triode",     "Pentode",      "Class A",  "Germanium",
        "JFET",       "Op-amp",       "Push-pull", "Class AB",
        "Discrete",   "Cascode",      "1073 Class-A", "2520 DOA",
        "Vari-Mu Tube",
    };
    pub const hints = [_][]const u8{
        "12AX7 common-cathode tube",
        "EF86 steady-screen pentode",
        "24V single-ended silicon",
        "Leaky vintage germanium BJT",
        "Self-biased junction FET",
        "High-gain IC op-amp",
        "Balanced dual-triode output",
        "Complementary crossover pair",
        "Asymmetric discrete gain",
        "Stacked dual-triode cascode",
        "3-stage British Class-A BJT",
        "Bipolar diff-pair discrete OA",
        "6386 remote-cutoff dual tube",
    };
    pub const count = names.len;
};
/// The output of a stage for each input. Where it clips sooner, the input is 1.4, the
/// slope around rest is 1, and rest is at 0.
pub const Curve = struct {
    points: [count + 1]f32,
    const count = 4096;
    const reach = 12;
    pub fn init(kind: Circuit) Curve {
        return at_(kind, room);
    }
    /// The same at so many degrees Celsius.
    fn at_(kind: Circuit, heat: f64) Curve {
        // How far it goes in volts, found where the slope has halved.
        const cool = slopeOf(kind, 0, room);
        var volts: f64 = 0.0005;
        while (volts < 400 and slopeOf(kind, volts, room) / cool > 0.5 and slopeOf(kind, -volts, room) / cool > 0.5) volts *= 1.02;
        // Heat moves where it clips, so the volts stay those of a cool one.
        const unit = volts / 1.4;
        const around = slopeOf(kind, 0, heat);
        const rest = solve(kind, 0, heat);
        var c: Curve = undefined;
        for (&c.points, 0..) |*y, i| {
            const x = (@as(f64, @floatFromInt(i)) / count * 2 - 1) * reach;
            y.* = @floatCast((solve(kind, x * unit, heat) - rest) / (around * unit));
        }
        return c;
    }
    pub fn at(c: *const Curve, x: Pair) Pair {
        const place = (@max(both(-reach), @min(both(reach), x)) + both(reach)) * both(@as(f32, count) / (2.0 * @as(f32, reach)));
        var out: Pair = undefined;
        inline for (0..2) |side| {
            // No number is taken for the middle.
            const p = if (place[side] >= 0) place[side] else @as(f32, count) / 2;
            const i: usize = @min(count - 1, @as(usize, @intFromFloat(p)));
            const part = p - @as(f32, @floatFromInt(i));
            out[side] = c.points[i] + (c.points[i + 1] - c.points[i]) * part;
        }
        return out;
    }
    /// The same stage with some of its output taken back from its input. What is left
    /// is just as loud, and straighter until it clips, which it then does at once.
    pub fn held(c: *const Curve, back: f32) Curve {
        var out: Curve = undefined;
        const grid = struct {
            fn at(i: usize) f32 {
                return (@as(f32, @floatFromInt(i)) / count * 2 - 1) * reach;
            }
        }.at;
        // Both rise with the point inside, so one walk finds all of them.
        var j: usize = 0;
        for (&out.points, 0..) |*y, i| {
            const wish = grid(i) * (1 + back);
            while (j < count and grid(j + 1) + back * c.points[j + 1] < wish) j += 1;
            if (j == count) {
                y.* = c.points[count];
                continue;
            }
            const low = grid(j) + back * c.points[j];
            const high = grid(j + 1) + back * c.points[j + 1];
            y.* = c.points[j] + (c.points[j + 1] - c.points[j]) * std.math.clamp((wish - low) / (high - low), 0, 1);
        }
        return out;
    }
    fn slopeOf(kind: Circuit, volts: f64, heat: f64) f64 {
        const h = 0.0002;
        return (solve(kind, volts + h, heat) - solve(kind, volts - h, heat)) / (2 * h);
    }
    /// How a circuit is at a temperature, between what it is when it is freezing, in a
    /// room and hot. Only transistors ask for it. Tubes heat themselves.
    pub fn warmed(kind: Circuit, heat: f32) Curve {
        const plain = &curves()[@backingInt(kind)];
        const which = std.mem.indexOfScalar(Circuit, &moody, kind) orelse return plain.*;
        const other = &all()[Circuit.count + which + @as(usize, if (heat < room) 0 else moody.len)];
        const far = std.math.clamp(if (heat < room) (room - heat) / (room - freezing) else (heat - room) / (hottest - room), 0, 1);
        var out: Curve = undefined;
        for (&out.points, plain.points, other.points) |*y, a, b| y.* = a + (b - a) * far;
        return out;
    }
};
pub const room = 25;
const freezing = 0;
pub const hottest = 60;
/// Those that change with the temperature.
const moody = [_]Circuit{ .class_a, .germanium, .class_ab, .class_a_1073 };
/// All of them, as they are in a room.
pub fn curves() *const [Circuit.count]Curve {
    return all()[0..Circuit.count];
}
/// After those in a room come the ones that are cold, and then the ones that are hot.
/// They are always the same, so they are worked out once for everybody. That is when a
/// device is made, and not while it plays.
fn all() *const [Circuit.count + 2 * moody.len]Curve {
    const kept = struct {
        var data: [Circuit.count + 2 * moody.len]Curve = undefined;
        var state: std.atomic.Value(u8) = .init(0);
        fn one(i: usize) void {
            data[i] = if (i < Circuit.count) .init(@fromBackingInt(@intCast(i))) else .at_(moody[(i - Circuit.count) % moody.len], if (i < Circuit.count + moody.len) freezing else hottest);
        }
    };
    if (kept.state.load(.acquire) != 2) {
        if (kept.state.cmpxchgStrong(0, 1, .acquire, .acquire) == null) {
            // Side by side, so that nobody has to wait for the sum of them.
            var helpers: [kept.data.len]?std.Thread = undefined;
            for (&helpers, 0..) |*h, i| {
                h.* = std.Thread.spawn(.{}, kept.one, .{i}) catch null;
                if (h.* == null) kept.one(i);
            }
            for (helpers) |h| if (h) |x| x.join();
            kept.state.store(2, .release);
        } else while (kept.state.load(.acquire) != 2) std.atomic.spinLoopHint();
    }
    return &kept.data;
}
/// The output in volts, turned so that it rises with the input. Each of them is a
/// current through the part that amplifies, and the same current through its load: the
/// voltage where both agree is found by halving.
fn solve(kind: Circuit, in: f64, heat: f64) f64 {
    switch (kind) {
        // Half of a 12AX7 with 100k to 250 V, after Norman Koren.
        .triode => return -triode(in - 1.3),
        // Two of them that pull a transformer in turns. Each has less current at rest
        // than one alone, and what both do in the same way cancels out.
        .push_pull => return (triode(-in - 1.7) - triode(in - 1.7)) / 2,
        // An EF86 with a steady screen: the current hardly asks what the plate does.
        .pentode => {
            const grid = grid_(in - 2.0);
            const plate = agree(250, 220e3, grid, struct {
                fn current(vg: f64, vp: f64) f64 {
                    const e = @max(0, vg + 140.0 / 38.0);
                    return 0.00042 * e * @sqrt(e) * std.math.atan(vp / 12) * (2.0 / std.math.pi);
                }
            }.current);
            return -plate;
        },
        // One silicon transistor on 24 V, held by its emitter resistor.
        .class_a => return -transistor(in + 1.45, 24, 3300, 240, 1e-14, 0.02585, 1.11, 0.9, heat),
        // One of germanium: leaky, and held by less.
        .germanium => return -transistor(in + 0.2, 9, 4700, 33, 2e-6, 0.0262, 0.67, 0.7, heat),
        .jfet => {
            // The source resistor holds it, so gate and current are found together.
            var low: f64 = 0;
            var high: f64 = 0.012;
            for (0..60) |_| {
                const i = (low + high) / 2;
                const gate = @min(0.3, in - i * 680);
                const over = @max(0, 1 + gate / 2.5);
                const free = 0.006 * over * over;
                // Close to the ground, it is a resistor.
                const drain = 24 - i * (3300 + 680);
                const knee = 2.5 * over;
                const can = if (drain <= 0) 0 else if (drain >= knee) free else free * (drain / knee) * (2 - drain / knee);
                if (can > i) low = i else high = i;
            }
            return (low + high) / 2 * 3300;
        },
        // Much gain that is held back by feedback, two output transistors that hand over
        // in the middle, and rails.
        .opamp => {
            const rail = 15.0;
            const gain = 800.0;
            const feedback = 0.1;
            var low: f64 = -rail;
            var high: f64 = rail;
            for (0..60) |_| {
                const y = (low + high) / 2;
                const u = gain * (in - feedback * y);
                const handed = u - 0.35 * std.math.tanh(u / 0.6);
                if (rail * std.math.tanh(handed / rail) > y) low = y else high = y;
            }
            return (low + high) / 2;
        },
        // An output of two transistors that hardly overlap, with little feedback around
        // it: small sounds have to climb over the place where one hands over.
        .class_ab => {
            const rail = 12.0;
            const over = 0.11;
            // The warmer it is, the more current stands in both, and the smaller is the
            // place where neither of them holds.
            const stands = @exp2((heat - room) / 20);
            var low: f64 = -rail;
            var high: f64 = rail;
            for (0..60) |_| {
                const y = (low + high) / 2;
                const u = 5 * (in - 0.7 * y);
                // What the two let through into the load, for the voltage across them.
                const across = rail * std.math.tanh(u / rail) - y;
                if (0.12 * stands * over * std.math.sinh(@max(-60, @min(60, across / over))) * 8 > y) low = y else high = y;
            }
            return (low + high) / 2;
        },
        // An amplifier of single parts: less gain to hold it than a chip has, and a way
        // up that ends sooner than the way down.
        .discrete => {
            const gain = 45.0;
            var low: f64 = -15;
            var high: f64 = 13;
            for (0..60) |_| {
                const y = (low + high) / 2;
                const u = gain * (in - 0.1 * y) + 0.6;
                const rail: f64 = if (u > 0) 13 else 15;
                const bent = u / std.math.pow(f64, 1 + std.math.pow(f64, @abs(u) / rail, 2.4), 1.0 / 2.4);
                if (bent > y) low = y else high = y;
            }
            return (low + high) / 2;
        },
        // Stacked dual-triode cascode: common-cathode lower 12AX7 feeding a
        // common-grid upper triode biased at 95 V into a 100k plate load on 250 V.
        .cascode => {
            const vg1 = grid_(in - 0.45);
            const supply = 250.0;
            const load = 100e3;
            const vg2_fixed = 95.0;
            var low: f64 = 0;
            var high: f64 = supply;
            for (0..60) |_| {
                const vp = (low + high) / 2;
                // Find intermediate cathode/plate node vm in [0, vp] where Ip1 == Ip2.
                var ml: f64 = 0;
                var mh: f64 = vp;
                for (0..40) |_| {
                    const vm = (ml + mh) / 2;
                    const bot = triodeCurrent(vg1, vm);
                    const upper = triodeCurrent(grid_(vg2_fixed - vm), vp - vm);
                    if (bot < upper) ml = vm else mh = vm;
                }
                const vm = (ml + mh) / 2;
                const ip = triodeCurrent(vg1, vm);
                if ((supply - vp) / load > ip) low = vp else high = vp;
            }
            return -(low + high) / 2;
        },
        // Three-stage British Class-A discrete silicon preamp (BA283-inspired):
        // bootstrapped driver feeding a high-current Class-A output transistor on 24 V
        // with local negative feedback around the pair.
        .class_a_1073 => {
            var low: f64 = -10.5;
            var high: f64 = 11.5;
            const rest1 = transistor(1.55, 24, 6800, 390, 1e-14, 0.02585, 1.11, 0.88, heat);
            const rest2 = transistor(1.75, 24, 1800, 150, 2.5e-14, 0.02585, 1.11, 0.92, heat);
            for (0..60) |_| {
                const y = (low + high) / 2;
                const err = in - 0.14 * y;
                const v1 = -(transistor(err + 1.55, 24, 6800, 390, 1e-14, 0.02585, 1.11, 0.88, heat) - rest1);
                const v2 = -(transistor(v1 * 0.42 + 1.75, 24, 1800, 150, 2.5e-14, 0.02585, 1.11, 0.92, heat) - rest2);
                const out = 1.45 * v2;
                if (out > y) low = y else high = y;
            }
            return (low + high) / 2;
        },
        // Bipolar differential-pair discrete op-amp (2520-inspired) on +/-16 V rails:
        // degenerated NPN diff pair, constant-current VAS, and Class-AB follower
        // under closed-loop negative feedback.
        .doa_2520 => {
            var low: f64 = -15.4;
            var high: f64 = 14.8;
            for (0..60) |_| {
                const y = (low + high) / 2;
                const err = in - 0.12 * y;
                const diff = std.math.tanh(err / 0.17);
                const vas = 24.0 * diff + 0.18 * err;
                const rail: f64 = if (vas >= 0) 14.8 else 15.4;
                const out = rail * std.math.tanh(vas / rail);
                if (out > y) low = y else high = y;
            }
            return (low + high) / 2;
        },
        // Balanced push-pull 6386 remote-cutoff (variable-mu) dual triode:
        // exponential transconductance gives progressive soft-knee compression
        // with subtle 6% half-section mismatch for warm 2nd + 3rd harmonics.
        .varimu => {
            const p_pos = agree(250, 22e3, grid_(-in - 2.2), struct {
                fn current(vg: f64, vp: f64) f64 {
                    return 0.0085 * (vp / (vp + 45.0)) * @exp(@min(10.0, (vg + 1.5) / 3.8));
                }
            }.current);
            const p_neg = agree(250, 22e3, grid_(in - 2.2), struct {
                fn current(vg: f64, vp: f64) f64 {
                    return 0.0090 * (vp / (vp + 45.0)) * @exp(@min(10.0, (vg + 1.5) / 3.8));
                }
            }.current);
            return (p_pos - p_neg) * 0.5;
        },
    }
}
fn triodeCurrent(vg: f64, vp: f64) f64 {
    if (vp <= 0) return 0;
    const e = vp / 600 * std.math.log1p(@exp(@min(300, 600 * (0.01 + vg / @sqrt(300 + vp * vp)))));
    return 2 * std.math.pow(f64, @max(0, e), 1.4) / 1060;
}
/// The plate of half a 12AX7 with its grid at so many volts.
fn triode(volts: f64) f64 {
    return agree(250, 100e3, grid_(volts), triodeCurrent);
}
/// Above the cathode, a grid draws current, and what feeds it gives way.
fn grid_(v: f64) f64 {
    const soft = 0.12;
    const over = soft * std.math.log1p(@exp(@min(200, v / soft)));
    return v - over * 0.93;
}
fn agree(supply: f64, load: f64, grid: f64, comptime current: fn (f64, f64) f64) f64 {
    var low: f64 = 0;
    var high: f64 = supply;
    for (0..60) |_| {
        const v = (low + high) / 2;
        if ((supply - v) / load > current(grid, v)) low = v else high = v;
    }
    return (low + high) / 2;
}
/// `leak` and `volts` are those in a room, and `gap` is the energy of its crystal in
/// electron volts: the smaller it is, the more leaks with every degree. The resistors
/// that set it to work hold back a part of that, which is `holds`.
fn transistor(cool: f64, supply: f64, load: f64, emitter: f64, still: f64, volts: f64, gap: f64, holds: f64, celsius: f64) f64 {
    const kelvin = 273.15;
    const ratio = (celsius + kelvin) / (room + kelvin);
    const heat = volts * ratio;
    const more = 3 * @log(ratio) + gap / volts * (1 - 1 / ratio);
    const leak = still * @exp(more);
    const base = cool - holds * (more * heat - (ratio - 1) * volts * @log(0.001 / still));
    var low: f64 = 0;
    var high: f64 = supply / (load + emitter);
    for (0..60) |_| {
        const i = (low + high) / 2;
        const across = supply - i * (load + emitter);
        const free = leak * @exp(@min(80, (base - i * emitter) / heat));
        const can = free * (1 - @exp(-@max(0, across) / (heat * 4)));
        if (can > i) low = i else high = i;
    }
    return supply - (low + high) / 2 * load;
}

/// An amplifier stage with what it remembers: a capacitor that holds its working point,
/// and one in front of a grid that takes long to let go of what it was charged with.
pub const Stage = struct {
    curve: *const Curve,
    held: Pair = both(0),
    charge: Pair = both(0),
    bias: f32 = 0,
    rest: f32 = 0,
    even: f32 = 1,
    give: f32 = 0,
    hold: f32 = 0,
    let: f32 = 0,
    tube: bool = false,
    /// `bias` goes from -1 to 1. `rate` is that of the ticks.
    pub fn set(s: *Stage, kind: Circuit, bias: f32, rate: f32) void {
        s.bias = bias;
        s.rest = s.curve.at(both(bias))[0];
        const near = s.curve.at(.{ bias - 0.01, bias + 0.01 });
        s.even = 1 / @max(0.05, (near[1] - near[0]) / 0.02);
        s.tube = kind == .triode or kind == .pentode or kind == .push_pull or kind == .cascode or kind == .varimu;
        s.give = switch (kind) {
            .triode => 0.25,
            .pentode => 0.15,
            .class_a, .jfet => 0.08,
            .germanium => 0.3,
            .opamp, .class_ab => 0,
            .push_pull => 0.12,
            .discrete => 0.04,
            .cascode => 0.22,
            .class_a_1073 => 0.14,
            .doa_2520 => 0.05,
            .varimu => 0.36,
        };
        s.hold = d.reach(33, rate);
        s.let = d.reach(90, rate);
    }
    pub fn tick(s: *Stage, x: Pair) Pair {
        const u = x + both(s.bias) - s.held * both(s.give) - s.charge;
        const y = (s.curve.at(u) - both(s.rest)) * both(s.even);
        s.held += (y - s.held) * both(s.hold);
        if (s.tube) s.charge += (@max(both(0), u - both(1.6)) * both(0.5) - s.charge) * both(s.let);
        return y;
    }
};

/// A transformer. Its core gathers what the voltage has been, and the lower and louder a
/// tone is, the more it holds. When it is full, the winding is only a wire.
pub const Iron = struct {
    flux: Pair = both(0),
    /// Parts of the core that only move once they are pulled for far enough.
    grains: [3]Pair = @splat(both(0)),
    top: d.Svf = .{},
    pub const names = [_][]const u8{ "Off", "Nickel", "Steel" };
    pub const Setup = struct {
        h: f32 = 0,
        corner: f32 = 0,
        full: f32 = 1,
        drag: f32 = 0,
        top: d.Svf.Setup = .{},
        /// `kind` counts from 1, for 0 is none.
        pub fn init(kind: usize, rate: f32) Setup {
            const steel = kind == 2;
            // Full at a tone of 1.0 at this many hertz.
            const hz: f32 = if (steel) 34 else 52;
            return .{
                .h = 1 / rate,
                .corner = std.math.tau * @as(f32, if (steel) 9 else 4),
                .full = 1 / (std.math.tau * hz),
                .drag = if (steel) 9 else 2.5,
                .top = .init(.low, if (steel) 27000 else 40000, if (steel) 0.85 else 0.7, 0, rate),
            };
        }
        /// With something else at its winding than it was made for, from 0 for far too
        /// much to 1 for nothing at all. In the middle it is as above. A winding that
        /// nothing holds rings at the top, and one that has to give too much is dull.
        pub fn loaded(kind: usize, load: f32, rate: f32) Setup {
            return between(kind, load, 0, rate);
        }
        /// With what feeds it as well, from 0 for something that gives any current to 1
        /// for something that can hardly give any. What the core draws then takes away
        /// from the sound itself: the lows get thin and bend sooner, and the top is dull.
        pub fn between(kind: usize, load: f32, source: f32, rate: f32) Setup {
            var s = init(kind, rate);
            if (load == 0.5 and source == 0) return s;
            const steel = kind == 2;
            const off = load * 2 - 1;
            const hz: f32 = (if (steel) @as(f32, 27000) else 40000) * @exp2((if (off > 0) -0.9 * off else 2.2 * off) - 2 * source);
            const q: f32 = (if (steel) @as(f32, 0.85) else 0.7) * @exp2((if (off > 0) 1.9 * off else 0.6 * off) - source);
            s.top = .init(.low, hz, q, 0, rate);
            // The coil passes less of the lowest tones to a heavy load.
            if (off < 0) s.corner *= 1 - 5 * off;
            s.corner *= 1 + 5 * source;
            return s;
        }
    };
    pub fn tick(t: *Iron, s: *const Setup, x: Pair) Pair {
        var stuck = both(0);
        inline for (&t.grains, [3]f32{ 0.02, 0.08, 0.3 }, [3]f32{ 1, 0.7, 0.5 }) |*g, size, part| {
            const r = both(size * s.full);
            g.* = @max(t.flux - r, @min(t.flux + r, g.*));
            stuck += (t.flux - g.*) * both(part);
        }
        stuck *= both(s.drag * std.math.tau);
        // What is on the core at the end of the step decides about the step.
        var f = t.flux + (x - stuck) * both(s.h);
        const most = both(3 * s.full);
        for (0..2) |_| {
            const a = f / both(s.full);
            const a2 = a * a;
            const a6 = a2 * a2 * a2;
            const draws = f * both(s.corner) * (both(1) + both(24) * a6);
            const steep = both(s.corner) * (both(1) + both(168) * a6);
            f -= (f - t.flux - (x - stuck - draws) * both(s.h)) / (both(1) + both(s.h) * steep);
            f = @max(-most, @min(most, f));
        }
        const y = (f - t.flux) / both(s.h);
        t.flux = f;
        return t.top.tick(&s.top, y);
    }
};

/// Magnetized tape after David Jiles and David Atherton: what it keeps lags behind what
/// magnetizes it. The more bias there is, the less it lags.
pub const Oxide = struct {
    const Wide = @Vector(2, f64);
    m: Wide = @splat(0),
    h: Wide = @splat(0),
    pub const Setup = struct {
        /// How soon it is full, how much it lags, and how much of it gives way at once.
        soft: f64 = 0.4,
        lag: f64 = 0.3,
        loose: f64 = 0.2,
        drive: f64 = 1,
        out: f64 = 1,
        /// `level` is how loud a tone comes out as it went in.
        pub fn init(drive: f32, soft: f32, bias: f32, level: f32) Setup {
            var s = Setup{ .soft = soft, .lag = 0.42 * @exp(-1.3 * @as(f64, bias)), .loose = std.math.clamp(0.42 + 0.33 * @as(f64, bias), 0.05, 0.8), .drive = drive };
            // Two times around, of which the second counts.
            var o = Oxide{};
            var sum: f64 = 0;
            for (0..128) |i| {
                const x = level * @sin(std.math.tau * @as(f32, @floatFromInt(i)) / 64);
                const y = o.tick(&s, both(x))[0];
                if (i >= 64) sum += @as(f64, y) * y;
            }
            s.out = level * std.math.sqrt1_2 / @max(1e-6, @sqrt(sum / 64));
            return s;
        }
    };
    fn w(v: f64) Wide {
        return @splat(v);
    }
    /// How much further it gets magnetized for each step of the field.
    fn slope(s: *const Setup, m: Wide, h: Wide, way: Wide) Wide {
        const q = (h + m * w(0.0016)) / w(s.soft);
        const near = @abs(q) < w(0.02);
        const safe = @select(f64, near, w(1), q);
        const e = @exp(@max(w(-60), @min(w(60), safe + safe)));
        // One pole of the two is where e is 1, and `safe` keeps away from it.
        const coth = (e + w(1)) / (e - w(1));
        const rest = @select(f64, near, q / w(3), coth - w(1) / safe);
        const bend = @select(f64, near, w(1.0 / 3.0), w(1) / (safe * safe) - coth * coth + w(1));
        const gap = rest - m;
        // What is pushed back does not follow at once.
        const moves = @select(f64, gap * way > w(0), w(1), w(0));
        const hard = moves * gap * way / @max(w(0.02), w(s.lag) - way * gap * w(0.0016));
        return @max(w(0), @min(w(40), w(1 - s.loose) * hard + w(s.loose / s.soft) * bend));
    }
    pub fn tick(o: *Oxide, s: *const Setup, x: Pair) Pair {
        var to: Wide = @floatCast(x);
        to = @max(w(-24), @min(w(24), to * w(s.drive)));
        const step = (to - o.h) * w(0.5);
        const way = @select(f64, step >= w(0), w(1), w(-1));
        for (0..2) |_| {
            const one = slope(s, o.m, o.h, way) * step;
            const two = slope(s, o.m + one * w(0.5), o.h + step * w(0.5), way) * step;
            o.m = @max(w(-1.05), @min(w(1.05), o.m + two));
            o.h += step;
        }
        o.h = to;
        return @floatCast(o.m * w(s.out));
    }
};

const testing = std.testing;
test "every circuit has its rest at 0 and its own way of bending" {
    for (std.enums.values(Circuit)) |kind| {
        const c = Curve.init(kind);
        errdefer std.debug.print("{t}\n", .{kind});
        try testing.expectApproxEqAbs(0, c.at(both(0))[0], 1e-5);
        try testing.expectApproxEqRel(1, c.at(both(0.01))[0] / 0.01, 0.03);
        for (c.points[0..Curve.count], c.points[1..]) |a, b| try testing.expect(b >= a - 1e-4);
        // It ends somewhere on both sides.
        const top = c.at(both(12))[0];
        const bottom = -c.at(both(-12))[0];
        try testing.expect(top > 0.3 and top < 8 and bottom > 0.3 and bottom < 8);
    }
}
test "a core is full with low tones long before it is with high ones" {
    const rate = 96000;
    for ([_]usize{ 1, 2 }) |kind| {
        const s = Iron.Setup.init(kind, rate);
        var ways: [3]f32 = undefined;
        for ([_]f32{ 25, 200, 2000 }, &ways) |hz, *bent| {
            var t = Iron{};
            var power: f64 = 0;
            var c: f64 = 0;
            var q: f64 = 0;
            for (0..rate) |i| {
                const p = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
                const y = t.tick(&s, both(@floatCast(@sin(p))))[0];
                try testing.expect(std.math.isFinite(y));
                if (i < rate / 2) continue;
                power += @as(f64, y) * y;
                c += y * @cos(p);
                q += y * @sin(p);
            }
            const n = rate / 2.0;
            const own = (c * c + q * q) * 2 / (n * n);
            bent.* = @floatCast(@sqrt(@max(0, power / n - own) / own));
        }
        errdefer std.debug.print("{s}: {any}\n", .{ Iron.names[kind], ways });
        try testing.expect(ways[0] > 0.05 and ways[1] < 0.02 and ways[2] < 0.002);
    }
}
test "tape keeps what was there, and less so with bias" {
    var kept: [2]f64 = undefined;
    for ([_]f32{ -1, 1 }, &kept) |bias, *k| {
        const s = Oxide.Setup.init(1, 0.4, bias, 0.25);
        var o = Oxide{};
        for (0..2000) |i| _ = o.tick(&s, both(@sin(@as(f32, @floatFromInt(i)) * 0.01) * 2));
        for (0..101) |i| _ = o.tick(&s, both(2 - @as(f32, @floatFromInt(i)) * 0.02));
        k.* = o.m[0];
    }
    try testing.expect(kept[0] > 0.2 and kept[1] < kept[0] * 0.6 and kept[1] > 0);
    // Whatever comes in, it stays a number.
    var r = std.Random.DefaultPrng.init(4);
    const x = r.random();
    for (0..200) |_| {
        const s = Oxide.Setup.init(@exp(x.float(f32) * 6 - 2), 0.1 + x.float(f32), x.float(f32) * 2 - 1, 0.25);
        var o = Oxide{};
        for (0..200) |_| {
            const y = o.tick(&s, .{ (x.float(f32) - 0.5) * @exp(x.float(f32) * 8), x.float(f32) });
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]) and @abs(o.m[0]) <= 1.05);
        }
    }
}
