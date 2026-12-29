//! The equalizers of old consoles and racks, as circuits. A band is a branch of a coil
//! and a capacitor, or of one of them, that hangs on a node with others. All of them
//! come down to one form: with the current of each branch as B, from 0 to 1,
//!
//!     H = (1 + n1 B1 + n2 B2 + ...) / (1 + d1 B1 + d2 B2 + ...)
//!
//! What stands alone has a node of its own. Where bands share one, they pull on each
//! other as they do in the hardware, and that is solved within the same sample. Only
//! the program equalizer is laid out in another way and solved by itself.
//! After Docs/EQS. The values there are fitted to published controls and curves, and
//! not measured from a unit, and so are these.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;

pub const Model = enum {
    /// One wide bell from a coil, first-order shelves, one transistor in class A.
    oak73,
    /// Four bands, two of them with a narrow setting, and an output in class AB.
    oak81,
    /// Bells that get narrower the further they are turned, in steps.
    flint55,
    /// The large console with free middle bands, as it was at first and later on.
    brown_e,
    black_e,
    /// Two bands on one node each: an idle one still changes its neighbor.
    fern_a,
    /// All lifts share one passive node, all cuts another. Shelves dip where they turn.
    basalt,
    /// Two peaks and a dip on one passive node.
    clay_m5,
    /// The tube program equalizer that lifts and cuts the bass at once.
    clay_p1,
    /// Passive inductor EQ with Lustraphone-style transformer and discrete amp.
    helios69,

    pub const names = [_][]const u8{ "Oak 73", "Oak 81", "Flint 55", "Brown E", "Black E", "Fern A", "Basalt MP", "Clay M5", "Clay P1", "Helios 69" };
    /// What each of them is, for a list to choose from.
    pub const hints = [_][]const u8{ "One coil bell, class A", "Four bands, class AB", "Narrower as it is turned", "Large console, wide", "Large console, tight", "Bands pull on each other", "Passive, all in parallel", "Passive middle, tubes", "Passive bass and air", "Passive inductor, discrete amp" };
    /// Those that can take any bands, for devices without a panel of switches.
    pub const free = names[0..8];
    /// Choices for a device, where the first is what it does without all this.
    pub fn labels(comptime first: []const u8, comptime rest: []const []const u8) []const []const u8 {
        return &([_][]const u8{first} ++ rest[0..rest.len].*);
    }
    /// For a choice whose first entry is none of them.
    pub fn at(pick: usize) ?Model {
        return if (pick == 0 or pick > names.len) null else @fromBackingInt(@intCast(pick - 1));
    }
};

// ---- What a circuit is asked for.

pub const Band = struct {
    kind: enum { off, bell, low, high } = .off,
    hz: f32 = 1000,
    db: f32 = 0,
    /// Between the places where half of the decibels are left. A shelf only asks for it
    /// in Basalt, where a narrow one dips deeper.
    q: f32 = 1,
};
pub const Cut = struct { hz: f32, order: u2 };
/// The knobs of the program equalizer, in decibels that are never negative.
pub const Program = struct { low: f32 = 60, lift: f32 = 0, cut: f32 = 0, high: f32 = 8000, peak: f32 = 0, q: f32 = 2, top: f32 = 10000, fall: f32 = 0 };
pub const Amp = struct { on: bool = true, db: f32 = 0 };
pub const most = 8;

// ---- The switches and knobs of each panel.

/// How the knobs of a channel stand, whatever they do in a model.
pub const Knobs = struct {
    hz: [4]f32 = .{ 100, 400, 2000, 10000 },
    db: [4]f32 = @splat(0),
    /// A bell and not a shelf, for the first and the last.
    bell: [2]bool = @splat(false),
    q: [2]f32 = @splat(1),
    high: ?f32 = null,
    low: ?f32 = null,
    /// Another cut of its own, and where. Without a place it is chosen by the model.
    dip: f32 = 0,
    dip_hz: ?f32 = null,
};
/// What the model makes of them: the places of its switches, and only those bands that
/// it has.
pub const Panel = struct {
    bands: [4]Band = @splat(.{}),
    dip: Band = .{},
    /// What cuts below and above.
    high: ?Cut = null,
    low: ?Cut = null,
    program: ?Program = null,

    pub fn of(model: Model, k: Knobs) Panel {
        var p = Panel{};
        const kinds = [4]@FieldType(Band, "kind"){ if (k.bell[0]) .bell else .low, .bell, .bell, if (k.bell[1]) .bell else .high };
        for (&p.bands, k.hz, k.db, kinds) |*b, hz, db, kind| b.* = .{ .kind = kind, .hz = hz, .db = db };
        p.bands[1].q = k.q[0];
        p.bands[2].q = k.q[1];
        // Those without a filter of their own get the plain one of the desk.
        if (k.high) |hz| p.high = .{ .hz = hz, .order = 2 };
        if (k.low) |hz| p.low = .{ .hz = hz, .order = 2 };
        const b = &p.bands;
        switch (model) {
            .oak73 => {
                b[0] = .{ .kind = .low, .hz = near(k.hz[0], &.{ 35, 60, 110, 220 }), .db = k.db[0] };
                // Its one bell goes where the third knob goes, which reaches all of its places.
                b[1] = .{};
                b[2].hz = near(k.hz[2], &.{ 360, 700, 1600, 3200, 4800, 7200 });
                b[2].q = 1.1;
                b[3] = .{ .kind = .high, .hz = 12000, .db = k.db[3] };
                if (k.high) |hz| p.high = .{ .hz = near(hz, &.{ 50, 80, 160, 300 }), .order = 3 };
            },
            .oak81 => {
                b[0].hz = near(k.hz[0], &.{ 33, 56, 100, 180, 330 });
                b[1].hz = near(k.hz[1], &.{ 220, 270, 330, 390, 470, 560, 680, 820, 1000, 1200 });
                b[2].hz = near(k.hz[2], &.{ 1500, 1800, 2200, 2700, 3300, 3900, 4700, 5600, 6800, 8200 });
                b[3].hz = near(k.hz[3], &.{ 3300, 4700, 6800, 10000, 15000 });
                b[0].q = 0.8;
                b[3].q = 0.8;
                // A switch, and not a knob.
                for (b[1..3]) |*x| x.q = if (x.q >= 1.5) 2.4 else 0.9;
                if (k.high) |hz| p.high = .{ .hz = near(hz, &.{ 27, 47, 82, 150, 270 }), .order = 3 };
                if (k.low) |hz| p.low = .{ .hz = near(hz, &.{ 3900, 5600, 8200, 12000, 18000 }), .order = 3 };
            },
            .flint55 => {
                b[0].hz = near(k.hz[0], &.{ 50, 100, 200, 300, 400 });
                b[1] = .{};
                b[2].hz = near(k.hz[2], &.{ 400, 800, 1500, 3000, 5000 });
                b[2].q = 1;
                b[3].hz = near(k.hz[3], &.{ 5000, 7000, 10000, 12500, 15000 });
                for (b) |*x| x.db = std.math.copysign(near(@abs(x.db), &.{ 0, 2, 4, 6, 9, 12 }), x.db);
                if (k.high != null) p.high = .{ .hz = 50, .order = 1 };
                if (k.low != null) p.low = .{ .hz = 15000, .order = 1 };
            },
            .brown_e, .black_e => {
                for (b, [4][2]f32{ .{ 30, 450 }, .{ 200, 2500 }, .{ 600, 7000 }, .{ 1500, 16000 } }) |*x, span| x.hz = std.math.clamp(x.hz, span[0], span[1]);
                for (b[1..3]) |*x| x.q = std.math.clamp(x.q, 0.5, 4);
                const outer: f32 = if (model == .brown_e) 0.7 else 1;
                b[0].q = outer;
                b[3].q = outer;
                if (k.high) |hz| p.high = .{ .hz = @min(hz, 350), .order = if (model == .brown_e) 2 else 3 };
                if (k.low) |hz| p.low = .{ .hz = @max(hz, 3000), .order = 2 };
            },
            .fern_a => {
                b[0] = .{ .kind = .low, .hz = near(k.hz[0], &.{ 50, 80, 100, 150 }), .db = k.db[0] };
                b[1].hz = near(k.hz[1], &.{ 250, 500, 1000, 2000 });
                b[1].q = 1.05;
                b[2].hz = near(k.hz[2], &.{ 3000, 5000, 7000, 9000 });
                b[2].q = 1.25;
                b[3] = .{ .kind = .high, .hz = near(k.hz[3], &.{ 8000, 10000, 12000, 15000 }), .db = k.db[3] };
                if (k.high) |hz| p.high = .{ .hz = near(hz, &.{ 25, 50, 100 }), .order = 3 };
                if (k.low) |hz| p.low = .{ .hz = near(hz, &.{ 9000, 12000, 15000 }), .order = 2 };
            },
            .basalt => {
                b[0].hz = near(k.hz[0], &.{ 22, 33, 47, 68, 100, 150, 220, 330, 470, 680, 1000 });
                b[1].hz = near(k.hz[1], &.{ 82, 120, 180, 270, 390, 560, 820, 1200, 1800, 2700, 3900 });
                b[2].hz = near(k.hz[2], &.{ 220, 330, 470, 680, 1000, 1500, 2200, 3300, 4700, 6800, 10000 });
                b[3].hz = near(k.hz[3], &.{ 560, 820, 1200, 1800, 2700, 3900, 5600, 8200, 12000, 16000, 27000 });
                for (b[1..3]) |*x| x.q = std.math.clamp(x.q, 1.5, 3);
                // The width knob of the outer ones stands in the middle.
                b[0].q = half;
                b[3].q = half;
            },
            .clay_m5 => {
                b[0] = .{};
                b[3] = .{};
                b[1] = .{ .kind = .bell, .hz = near(k.hz[1], &.{ 200, 300, 500, 700, 1000 }), .db = std.math.clamp(k.db[1], 0, 10), .q = 0.85 };
                b[2] = .{ .kind = .bell, .hz = near(k.hz[2], &.{ 1500, 2000, 3000, 4000, 5000 }), .db = std.math.clamp(k.db[2], 0, 8), .q = 1.1 };
                const middle = @sqrt(b[1].hz * b[2].hz);
                p.dip = .{ .kind = .bell, .hz = near(k.dip_hz orelse middle, &.{ 200, 300, 500, 700, 1000, 1500, 2000, 3000, 4000, 5000, 7000 }), .db = -std.math.clamp(k.dip, 0, 10), .q = 1.4 };
            },
            .clay_p1 => {
                const highs = [_]f32{ 3000, 4000, 5000, 8000, 10000, 12000, 16000 };
                // One peak. The third knob has it, and the last one if that is at rest,
                // because only that reaches the highest places.
                const third = k.db[2] > 0;
                const last = !third and k.db[3] > 0;
                b[0] = .{ .kind = .low, .hz = near(k.hz[0], &.{ 20, 30, 60, 100 }), .db = k.db[0] };
                b[1] = .{};
                b[2] = .{ .kind = .bell, .hz = near(k.hz[2], &highs), .db = @max(0, k.db[2]), .q = std.math.clamp(k.q[1], 0.5, 3.5) };
                b[3] = .{ .kind = if (last) .bell else .high, .hz = if (last) near(k.hz[3], &highs) else near(k.hz[3], &.{ 5000, 10000, 20000 }), .db = if (last) k.db[3] else @min(0, k.db[3]), .q = b[2].q };
                p.dip = .{ .kind = .low, .hz = b[0].hz, .db = -k.dip };
                p.program = .{
                    .low = b[0].hz,
                    .lift = @max(0, b[0].db),
                    .cut = k.dip + @max(0, -b[0].db),
                    .high = if (last) b[3].hz else b[2].hz,
                    .peak = if (last) b[3].db else b[2].db,
                    .q = b[2].q,
                    .top = if (last) 10000 else b[3].hz,
                    .fall = @max(0, -b[3].db),
                };
            },
            .helios69 => {
                // Bass: switched 60/100/200/400 Hz passive bell boost (0..15 dB, Q = 0.72 + 0.40 b)
                // or stepped 50 Hz RL low-cut shelf (-3..-15 dB in 3 dB steps).
                if (k.db[0] >= 0) {
                    const db = std.math.clamp(k.db[0], 0, 15);
                    b[0] = .{ .kind = .bell, .hz = near(k.hz[0], &.{ 60, 100, 200, 400 }), .db = db, .q = 0.72 + 0.40 * (db / 15) };
                } else {
                    const cut = near(-k.db[0], &.{ 3, 6, 9, 12, 15 });
                    b[0] = .{ .kind = .low, .hz = 50, .db = -cut, .q = 1 };
                }
                b[1] = .{};
                // Mid: 8 inductor taps (700 Hz .. 6 kHz), Peak (+15 dB) or Trough (-9.9 dB),
                // with gain-dependent width Q = 0.70 + 1.10 * a.
                const mid_hz = near(k.hz[2], &.{ 700, 1000, 1400, 2000, 2800, 3500, 4500, 6000 });
                const mid_db = std.math.clamp(k.db[2], -9.9, 15);
                const mid_amt = if (mid_db >= 0) mid_db / 15 else -mid_db / 9.9;
                b[2] = .{ .kind = .bell, .hz = mid_hz, .db = mid_db, .q = 0.70 + 1.10 * mid_amt };
                // Treble: fixed 10 kHz stepped RC shelf (-16..+12 dB in 4 dB steps).
                const treble_db = near(k.db[3], &.{ -16, -12, -8, -4, 0, 4, 8, 12 });
                b[3] = .{ .kind = .high, .hz = 10000, .db = treble_db, .q = 1 };
            },
        }
        return p;
    }
    /// Whether a band has a knob for its width, or a switch between shelf and bell.
    pub fn shapes(model: Model, band: usize) bool {
        return switch (model) {
            .oak81, .brown_e, .black_e, .basalt => true,
            .flint55 => band == 0 or band == 3,
            .clay_p1 => band == 2,
            .oak73, .fern_a, .clay_m5, .helios69 => false,
        };
    }
    /// Whether it can be tuned.
    pub fn moves(model: Model, band: usize) bool {
        return (model != .oak73 and model != .helios69) or band != 3;
    }
    /// Whether the model has another cut beside its bands.
    pub fn dips(model: Model) bool {
        return model == .clay_m5 or model == .clay_p1;
    }
    pub fn plan(p: *const Panel, model: Model, amp: Amp, rate: f32) Plan {
        var list: [5]Band = undefined;
        list[0..4].* = p.bands;
        // On the program equalizer this is one more knob for the same band.
        list[4] = if (p.program == null) p.dip else .{};
        var out = if (p.program) |x| Plan.program(x, amp, rate) else Plan.init(model, &list, amp, rate);
        if (p.high) |x| out.high = .init(x, true, rate);
        if (p.low) |x| out.low = .init(x, false, rate);
        return out;
    }
};
/// How wide a shelf of the passive one is with its knob in the middle, from 0.5 to 3.
pub const half = 1.2247449;
/// The place of a switch that is closest, by ear for frequencies.
fn near(x: f32, stops: []const f32) f32 {
    var best = stops[0];
    for (stops[1..]) |s| {
        const between = if (best > 0) @sqrt(best * s) else (best + s) / 2;
        if (x >= between) best = s;
    }
    return best;
}

// ---- The circuit.

/// A coil and a capacitor in a row, or one of them, and what its current does.
const Branch = struct {
    kind: enum { bell, low, high } = .bell,
    g: f32 = 0,
    k: f32 = 1,
    a1: f32 = 1,
    /// How much of a sound comes through at once. For the other two all that is needed.
    a2: f32 = 0,
    /// What it adds to the output, and what it takes from the node.
    n: f32 = 0,
    d: f32 = 0,

    /// `q` is what is left of the width once the node pulls on it.
    fn init(band: Band, q: f32, n: f32, down: f32, rate: f32) Branch {
        // The middle of what a band does is where half of its decibels are.
        const load = @sqrt((1 + n) * (1 + down));
        const t = @tan(std.math.pi * std.math.clamp(band.hz, 5, rate * 0.47) / rate);
        var b = Branch{ .n = n, .d = down };
        switch (band.kind) {
            .off, .bell => {
                b.g = t;
                b.k = 1 / (@max(0.05, q) * load);
                b.a1 = 1 / (1 + b.g * (b.g + b.k));
                b.a2 = b.g * b.a1;
            },
            .low => {
                b.kind = .low;
                b.g = t / load;
                b.a2 = b.g / (1 + b.g);
            },
            .high => {
                b.kind = .high;
                b.g = t * load;
                b.a2 = b.g / (1 + b.g);
            },
        }
        return b;
    }
    /// How much of what comes to the node now goes through it now.
    inline fn now(b: *const Branch) f32 {
        return switch (b.kind) {
            .bell => b.k * b.a2,
            .low => b.a2,
            .high => 1 - b.a2,
        };
    }
    fn response(b: *const Branch, t: f32) Complex {
        const r = Complex.at(0, t / b.g);
        return switch (b.kind) {
            .bell => Complex.at(1, 0).over(.at(1, (t / b.g - b.g / t) / b.k)),
            .low => Complex.at(1, 0).over(.at(1, r.im)),
            .high => r.over(.at(1, r.im)),
        };
    }
};
const Complex = struct {
    re: f32,
    im: f32,
    fn at(re: f32, im: f32) Complex {
        return .{ .re = re, .im = im };
    }
    fn plus(a: Complex, b: Complex, much: f32) Complex {
        return .{ .re = a.re + b.re * much, .im = a.im + b.im * much };
    }
    fn times(a: Complex, b: Complex) Complex {
        return .{ .re = a.re * b.re - a.im * b.im, .im = a.re * b.im + a.im * b.re };
    }
    fn over(a: Complex, b: Complex) Complex {
        const s = 1 / (b.re * b.re + b.im * b.im);
        return .{ .re = (a.re * b.re + a.im * b.im) * s, .im = (a.im * b.re - a.re * b.im) * s };
    }
    fn power(a: Complex) f32 {
        return a.re * a.re + a.im * a.im;
    }
};
/// Butterworth of the first to third order.
const Edge = struct {
    order: u2 = 0,
    above: bool = false,
    g: f32 = 0,
    part: f32 = 0,
    second: d.Svf.Setup = .{},

    fn init(c: Cut, above: bool, rate: f32) Edge {
        const hz = std.math.clamp(c.hz, 5, rate * 0.47);
        const g = @tan(std.math.pi * hz / rate);
        return .{ .order = c.order, .above = above, .g = g, .part = g / (1 + g), .second = if (c.order < 2) .{} else .init(if (above) .high else .low, hz, if (c.order == 2) std.math.sqrt1_2 else 1, 0, rate) };
    }
    fn power(e: *const Edge, t: f32) f32 {
        if (e.order == 0) return 1;
        const r = if (e.above) e.g / t else t / e.g;
        return 1 / (1 + std.math.pow(f32, r * r, @floatFromInt(e.order)));
    }
    const State = struct {
        one: Pair = both(0),
        rest: d.Svf = .{},
        inline fn tick(s: *State, e: *const Edge, input: Pair) Pair {
            var x = input;
            if (e.order == 0) return x;
            if (e.order != 2) {
                const low = s.one + (x - s.one) * both(e.part);
                s.one = low + low - s.one;
                x = if (e.above) x - low else low;
            }
            return if (e.order > 1) s.rest.tick(&e.second, x) else x;
        }
    };
};
/// The program equalizer: a source, what cuts the bass in a row with it, the bridge
/// with the coil that lifts the top, and what hangs on the output to ground. In volts,
/// kilohms and milliamperes.
const Ladder = struct {
    lift: f32 = 0,
    cut: f32 = 0,
    peak: f32 = 0,
    fall: f32 = 0,
    low: f32 = 0,
    below: f32 = 0,
    top: f32 = 0,
    coil: Branch = .{},
    const bridge: f32 = 9;
    const share = 0.94;

    fn init(p: Program, rate: f32) Ladder {
        const pole = struct {
            fn f(hz: f32, r: f32) f32 {
                const g = @tan(std.math.pi * std.math.clamp(hz, 5, r * 0.47) / r);
                return g / (1 + g);
            }
        }.f;
        const boost = @min(9.5, d.linear(p.peak));
        return .{
            // Each amount from the decibels that it makes alone.
            .lift = std.math.clamp((1 - (10 / d.linear(p.lift) - 1) / bridge) / share, 0, 1),
            .cut = 10 * (d.linear(p.cut) - 1),
            .peak = 1 / (10 / boost - 1) - 1 / bridge,
            .fall = (d.linear(p.fall) - 1) / 0.9,
            // The lift lies below the cut, and that leaves the dip above the bass.
            .low = pole(2.4 * p.low, rate),
            .below = pole(3.5 * p.low, rate),
            .top = pole(p.top, rate),
            .coil = .init(.{ .kind = .bell, .hz = p.high }, p.q, 0, 0, rate),
        };
    }
    const State = struct {
        low: Pair = both(0),
        below: Pair = both(0),
        top: Pair = both(0),
        one: Pair = both(0),
        two: Pair = both(0),
        inline fn tick(s: *State, l: *const Ladder, x: Pair) Pair {
            const c = &l.coil;
            const lift = share * l.lift;
            const down = 1 - lift + lift * (1 - l.low) + l.fall * (1 - l.top);
            const held = -(s.low * both(lift * (1 - l.low)) + s.top * both(l.fall * (1 - l.top)));
            const across = 1 / (1 / bridge + l.peak * c.k * c.a2);
            const rings = (s.one * both(c.a1) - s.two * both(c.a2)) * both(l.peak * c.k);
            const row = l.cut * l.below;
            const drops = s.below * both(l.cut * (1 - l.below));
            const i = ((x - drops + rings * both(across)) * both(down) + held) / both(1 + down * (row + across));
            const u = (i - rings) * both(across);
            const y = x - u - i * both(row) - drops;
            inline for (.{ &s.low, &s.top, &s.below }, .{ l.low, l.top, l.below }, .{ y, y, i }) |state, part, in| {
                const v = state.* + (in - state.*) * both(part);
                state.* = v + v - state.*;
            }
            const v1 = s.one * both(c.a1) + (u - s.two) * both(c.a2);
            const v2 = s.two + v1 * both(c.g);
            s.one = v1 + v1 - s.one;
            s.two = v2 + v2 - s.two;
            return y * both(10);
        }
    };
    fn power(l: *const Ladder, t: f32) f32 {
        const one = Complex.at(1, 0);
        const pole = struct {
            fn f(part: f32, at: f32) Complex {
                return Complex.at(1, 0).over(.at(1, at * (1 - part) / part));
            }
        }.f;
        const lift = share * l.lift;
        const shunt = one.plus(pole(l.low, t), -lift).plus(one.plus(pole(l.top, t), -1), l.fall);
        const over = Complex.at(1 / bridge, 0).plus(l.coil.response(t), l.peak);
        const row = one.over(over).plus(pole(l.below, t), l.cut);
        return 100 / one.plus(shunt.times(row), 1).power();
    }
};

/// All numbers of a circuit at one setting.
pub const Plan = struct {
    model: Model = .oak73,
    rate: f32 = 48000,
    amp: Amp = .{},
    branches: [2 * most]Branch = @splat(.{}),
    /// Where each node ends in that list.
    ends: [most]u8 = @splat(0),
    nodes: u8 = 0,
    /// The first amplifier stands behind so many nodes.
    split: u8 = 0,
    high: Edge = .{},
    low: Edge = .{},
    ladder: ?Ladder = null,

    /// Any bands, up to `most` of them.
    pub fn init(model: Model, bands: []const Band, amp: Amp, rate: f32) Plan {
        std.debug.assert(bands.len <= most);
        var p = Plan{ .model = model, .rate = rate, .amp = amp };
        var n: u8 = 0;
        switch (model) {
            .oak73, .oak81, .flint55, .brown_e, .black_e => for (bands) |b| if (b.kind != .off) {
                p.branches[n] = alone(b, if (model == .flint55) narrow(b) else b.q, 0, rate);
                n += 1;
                p.close(n);
            },
            .fern_a => {
                for (bands) |b| if (b.kind == .low or b.kind == .high) {
                    p.branches[n] = alone(b, b.q, 0.35, rate);
                    n += 1;
                };
                if (n > 0) p.close(n);
                p.split = p.nodes;
                var pair: u8 = 0;
                for (bands) |b| if (b.kind == .bell) {
                    p.branches[n] = alone(b, b.q, 0.55, rate);
                    n += 1;
                    pair += 1;
                    if (pair % 2 == 0) p.close(n);
                };
                if (pair % 2 == 1) p.close(n);
            },
            .basalt => for ([_]bool{ true, false }) |up| {
                const before = n;
                for (bands) |b| {
                    if (b.kind == .off) continue;
                    const lifts = b.db >= 0;
                    const size = @abs(b.db);
                    if (b.kind == .bell) {
                        if (lifts != up) continue;
                        p.branches[n] = passive(b, b.q * (0.7 + 0.3 * @min(1, size / 20)), size, up, rate);
                        n += 1;
                        continue;
                    }
                    if (lifts == up) {
                        p.branches[n] = passive(b, 1, size, up, rate);
                    } else {
                        // A shelf dips on its other side, the more so the narrower it is.
                        const w = std.math.clamp(@log(@max(0.01, b.q) / 0.5) / @log(6.0), 0, 1);
                        const bell = Band{ .kind = .bell, .hz = b.hz };
                        p.branches[n] = passive(bell, (1 + 2 * w) * (0.7 + 0.3 * @min(1, size / 20)), size * 12 * w * w / (20 - 8 * w), up, rate);
                    }
                    n += 1;
                }
                if (n > before) p.close(n);
                if (up) p.split = p.nodes;
            },
            .clay_m5, .clay_p1, .helios69 => {
                for (bands) |b| if (b.kind != .off) {
                    // A peak bridges the resistor that takes the level away, and a dip
                    // leads to ground.
                    const m = @min(9, d.linear(@abs(b.db)));
                    p.branches[n] = if (b.db >= 0) .init(b, b.q, 10 * (m - 1) / (10 - m), (m - 1) / (10 - m), rate) else .init(b, b.q, 0, m - 1, rate);
                    n += 1;
                };
                if (n > 0) p.close(n);
            },
        }
        return p;
    }
    pub fn program(x: Program, amp: Amp, rate: f32) Plan {
        return .{ .model = .clay_p1, .rate = rate, .amp = amp, .ladder = .init(x, rate) };
    }
    fn close(p: *Plan, end: u8) void {
        p.ends[p.nodes] = end;
        p.nodes += 1;
    }
    /// `load` is what it takes from the node while it is at rest.
    fn alone(b: Band, q: f32, load: f32, rate: f32) Branch {
        const m = d.linear(@abs(b.db));
        const much = (1 + load) * m - 1;
        return if (b.db >= 0) .init(b, q, much, load, rate) else .init(b, q, load, much, rate);
    }
    fn passive(b: Band, q: f32, size: f32, up: bool, rate: f32) Branch {
        const whole = 12;
        const m = @min(whole - 1, d.linear(size));
        const a = (m - 1) / (whole - m);
        return if (up) .init(b, q, whole * a, a, rate) else .init(b, q, a, whole * a, rate);
    }
    fn narrow(b: Band) f32 {
        const turn = b.db / 12;
        return b.q * (0.45 + 2.15 * turn * turn);
    }

    /// The level of a quiet tone, without the amplifiers.
    pub fn db(p: *const Plan, hz: f32) f32 {
        const t = @tan(std.math.pi * std.math.clamp(hz, 1, p.rate * 0.4999) / p.rate);
        var power = p.high.power(t) * p.low.power(t);
        if (p.ladder) |*l| power *= l.power(t);
        var from: usize = 0;
        for (p.ends[0..p.nodes]) |end| {
            var up = Complex.at(1, 0);
            var down = up;
            for (p.branches[from..end]) |*b| {
                const r = b.response(t);
                up = up.plus(r, b.n);
                down = down.plus(r, b.d);
            }
            power *= up.power() / down.power();
            from = end;
        }
        return 10 * @log10(@max(1e-12, power));
    }
    /// The same parts in the same places, so that one can glide into the other.
    fn like(a: *const Plan, b: *const Plan) bool {
        if (a.model != b.model or a.rate != b.rate or a.amp.on != b.amp.on or a.nodes != b.nodes or a.split != b.split or a.high.order != b.high.order or a.low.order != b.low.order) return false;
        if (!std.mem.eql(u8, &a.ends, &b.ends)) return false;
        for (a.branches, b.branches) |x, y| if (x.kind != y.kind) return false;
        return true;
    }
};

// ---- Sound.

/// An amplifier with its transformer. A tone at full level goes a good quarter of the
/// way to where it clips, and bands that are lifted go further.
const Color = struct {
    stage: ?studio.Stage = null,
    winding: ?studio.Iron.Setup = null,
    core: studio.Iron = .{},
    dc: Pair = both(0),
    gain: f32 = 1,
    trim: f32 = 1,
    gain_to: f32 = 1,
    trim_to: f32 = 1,
    creep: f32 = 0,
    approach: f32 = 0,
    const pad = 0.4;

    fn init(circuit: ?studio.Circuit, iron: usize, rate: f32) Color {
        var c = Color{ .creep = d.corner(3, rate), .approach = d.reach(6, rate) };
        if (circuit) |kind| {
            // They are worked out when a device is made, so nothing waits here.
            c.stage = .{ .curve = if (kind == .class_ab) steady() else &studio.curves()[@backingInt(kind)] };
            c.stage.?.set(kind, 0, rate);
        }
        if (iron != 0) {
            c.winding = .init(iron, rate);
            // An output transformer that is driven hard enough to stay even at the
            // bottom, down to a few hertz, until its core is full.
            c.winding.?.corner = std.math.tau * 2;
            c.winding.?.drag *= 0.08;
        }
        return c;
    }
    fn drive(c: *Color, db: f32) void {
        c.gain_to = pad * d.linear(db);
        c.trim_to = 1 / c.gain_to;
        // Just as loud at an ordinary level, whatever the drive.
        if (c.stage) |*s| {
            const ends = s.curve.at(Pair{ -0.25, 0.25 } * both(c.gain_to));
            c.trim_to = 0.5 / @max(0.01, (ends[1] - ends[0]) * s.even);
        }
    }
    inline fn tick(c: *Color, x: Pair) Pair {
        c.gain += (c.gain_to - c.gain) * c.approach;
        c.trim += (c.trim_to - c.trim) * c.approach;
        var y = x * both(c.gain);
        if (c.stage) |*s| y = s.tick(y);
        if (c.winding) |*w| y = c.core.tick(w, y);
        c.dc += (y - c.dc) * both(c.creep);
        return (y - c.dc) * both(c.trim);
    }
};
/// The output in class AB with the feedback around it, without which each change of
/// hands between its two halves would be far too plain. Worked out once.
fn steady() *const studio.Curve {
    const kept = struct {
        var curve: studio.Curve = undefined;
        var state: std.atomic.Value(u8) = .init(0);
    };
    if (kept.state.load(.acquire) != 2) {
        if (kept.state.cmpxchgStrong(0, 1, .acquire, .acquire) == null) {
            kept.curve = studio.curves()[@backingInt(studio.Circuit.class_ab)].held(4);
            kept.state.store(2, .release);
        } else while (kept.state.load(.acquire) != 2) std.atomic.spinLoopHint();
    }
    return &kept.curve;
}
fn colors(model: Model, rate: f32) [2]?Color {
    return switch (model) {
        .oak73 => .{ null, .init(.class_a, 2, rate) },
        .oak81 => .{ null, .init(.class_ab, 1, rate) },
        .flint55 => .{ null, .init(.discrete, 2, rate) },
        .brown_e, .black_e => .{ null, .init(.opamp, 0, rate) },
        .fern_a => .{ .init(.class_a, 0, rate), .init(.class_a, 0, rate) },
        .basalt => .{ .init(.triode, 0, rate), .init(.triode, 1, rate) },
        .clay_m5 => .{ null, .init(.triode, 2, rate) },
        .clay_p1 => .{ null, .init(.push_pull, 1, rate) },
        // Input Lustraphone-style nickel transformer + 3-stage Class-A preamp before the
        // passive inductor node, and discrete Class-A recovery amp after it.
        .helios69 => .{ .init(.class_a_1073, 1, rate), .init(.class_a, 0, rate) },
    };
}
/// A circuit with what it remembers.
const Chain = struct {
    plan: Plan = .{},
    target: Plan = .{},
    left: u32 = 0,
    one: [2 * most]Pair = @splat(both(0)),
    two: [2 * most]Pair = @splat(both(0)),
    ladder: Ladder.State = .{},
    high: Edge.State = .{},
    low: Edge.State = .{},
    colors: [2]?Color = .{ null, null },

    fn start(c: *Chain, p: *const Plan) void {
        c.* = .{ .plan = p.*, .target = p.* };
        if (!p.amp.on) return;
        c.colors = colors(p.model, p.rate);
        for (&c.colors) |*x| if (x.*) |*y| {
            y.drive(p.amp.db);
            y.gain = y.gain_to;
            y.trim = y.trim_to;
        };
    }
    fn aim(c: *Chain, p: *const Plan, frames: u32) void {
        if (std.meta.eql(p.*, c.target)) return;
        c.target = p.*;
        c.left = frames;
        if (frames == 0) c.plan = p.*;
        for (&c.colors) |*x| if (x.*) |*y| y.drive(p.amp.db);
    }
    fn glide(from: anytype, to: @TypeOf(from.*), step: f32) void {
        inline for (comptime std.meta.fieldNames(@TypeOf(to))) |name| {
            const x = &@field(from, name);
            const y = @field(to, name);
            switch (@typeInfo(@TypeOf(y))) {
                .float => x.* += (y - x.*) * step,
                .@"struct" => glide(x, y, step),
                else => {},
            }
        }
    }
    fn move(c: *Chain) void {
        const step = 1 / @as(f32, @floatFromInt(c.left));
        c.left -= 1;
        if (c.left == 0) {
            c.plan = c.target;
            return;
        }
        const p = &c.plan;
        const n: usize = if (p.nodes == 0) 0 else p.ends[p.nodes - 1];
        for (p.branches[0..n], c.target.branches[0..n]) |*b, to| glide(b, to, step);
        glide(&p.high, c.target.high, step);
        glide(&p.low, c.target.low, step);
        if (p.ladder) |*l| glide(l, c.target.ladder.?, step);
    }
    fn node(c: *Chain, from: usize, end: usize, x: Pair) Pair {
        var over: f32 = 1;
        var held = both(0);
        const list = c.plan.branches[from..end];
        const ones = c.one[from..end];
        const twos = c.two[from..end];
        // What all of them hold from before counts first. Then the node is known, and
        // each takes the same from it.
        for (list, ones, twos) |*b, one, two| {
            const own = switch (b.kind) {
                .bell => (one * both(b.a1) - two * both(b.a2)) * both(b.k),
                .low => one * both(1 - b.a2),
                .high => one * both(b.a2 - 1),
            };
            over += b.d * b.now();
            held += own * both(b.d);
        }
        const e = (x - held) * both(1 / over);
        var y = x;
        for (list, ones, twos) |*b, *one, *two| {
            const r = switch (b.kind) {
                .bell => r: {
                    const v1 = one.* * both(b.a1) + (e - two.*) * both(b.a2);
                    const v2 = two.* + v1 * both(b.g);
                    one.* = v1 + v1 - one.*;
                    two.* = v2 + v2 - two.*;
                    break :r v1 * both(b.k);
                },
                .low, .high => r: {
                    const v = one.* + (e - one.*) * both(b.a2);
                    one.* = v + v - one.*;
                    break :r if (b.kind == .low) v else e - v;
                },
            };
            // At rest both are the same, and the sound goes through untouched.
            y += r * both(b.n - b.d);
        }
        return y;
    }
    fn tick(c: *Chain, input: Pair) Pair {
        if (c.left > 0) c.move();
        const p = &c.plan;
        var x = c.high.tick(&p.high, input);
        if (p.ladder) |*l| x = c.ladder.tick(l, x);
        if (p.split == 0) if (c.colors[0]) |*a| {
            x = a.tick(x);
        };
        var from: usize = 0;
        for (p.ends[0..p.nodes], 1..) |end, i| {
            x = c.node(from, end, x);
            from = end;
            if (i == p.split) if (c.colors[0]) |*a| {
                x = a.tick(x);
            };
        }
        // What cuts the top of this one also cuts what its amplifiers add.
        const late = p.model == .fern_a;
        if (!late) x = c.low.tick(&p.low, x);
        if (c.colors[1]) |*a| x = a.tick(x);
        return if (late) c.low.tick(&p.low, x) else x;
    }
};

/// A circuit that can be turned, exchanged and taken out while it plays, without a
/// click and without coming out later than it went in.
pub const Rack = struct {
    chains: [2]Chain = @splat(.{}),
    /// Which of them plays, and which one did before. None is the sound as it came.
    to: ?u1 = null,
    from: ?u1 = null,
    /// How far the change is.
    part: f32 = 1,
    step: f32 = 0,
    /// Only the last of several changes during another one counts.
    waits: bool = false,
    wish: ?Plan = null,

    /// To be called where a device is made: the first one works out all amplifiers.
    pub fn prepare() void {
        _ = studio.curves();
        _ = steady();
    }
    /// `now` is for the first time, when nothing has played yet.
    pub fn set(r: *Rack, plan: ?Plan, now: bool) void {
        if (plan) |*p| if (r.to) |k| if (r.chains[k].target.like(p)) {
            r.waits = false;
            return r.chains[k].aim(p, if (now) 0 else @intFromFloat(0.005 * p.rate));
        };
        if (plan == null and r.to == null) {
            r.waits = false;
            return;
        }
        if (r.part < 1) {
            r.waits = true;
            r.wish = plan;
            return;
        }
        r.from = r.to;
        if (plan) |*p| {
            const k: u1 = if (r.to) |old| 1 - old else 0;
            r.chains[k].start(p);
            r.to = k;
            r.step = 1 / (0.02 * p.rate);
        } else r.to = null;
        r.part = if (now) 1 else 0;
    }
    pub fn active(r: *const Rack) bool {
        return r.to != null or r.part < 1;
    }
    pub fn tick(r: *Rack, x: Pair) Pair {
        const y = if (r.to) |k| r.chains[k].tick(x) else x;
        if (r.part == 1) return y;
        const old = if (r.from) |k| r.chains[k].tick(x) else x;
        r.part = @min(1, r.part + r.step);
        const out = old + (y - old) * both(r.part);
        if (r.part == 1 and r.waits) {
            r.waits = false;
            const next = r.wish;
            r.set(next, false);
        }
        return out;
    }
};
test {
    _ = @import("heirloom_tests.zig");
}
