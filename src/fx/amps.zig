//! Amplifiers for guitar and bass, solved as circuits: triode stages with their
//! load lines, the capacitors and knobs between them, the tone network, the
//! phase splitter, output tubes that push and pull a transformer, the supply that
//! gives way, and the speaker as the electrical load that it is. Everything is in
//! volts, amperes and ohms, so that the preamp of one amplifier can play into the
//! tone network of another and that into the output stage of a third.
//!
//! The tubes follow Norman Koren's equations. Part values are those commonly given
//! for amplifiers of each kind. None of them was measured from a real one.
const std = @import("std");
const math = std.math;

/// All amplifiers, for guitar first and then for bass. Songs store the number, so a
/// new one goes to the end.
pub const Amp = enum {
    prairie,
    wheatfield,
    salt_flat,
    chalk_cliff,
    slate,
    granite,
    lighthouse,
    lava_field,
    ice_shelf,
    old_harbor,
    deep_trench,
    peat_bog,
    sequoia,
    long_canyon,
    steel_pier,
    pub const names = [_][]const u8{ "Prairie", "Wheatfield", "Salt Flat", "Chalk Cliff", "Slate", "Granite", "Lighthouse", "Lava Field", "Ice Shelf", "Old Harbor", "Deep Trench", "Peat Bog", "Sequoia", "Long Canyon", "Steel Pier" };
    /// What kind of amplifier each of them is, and how many watts it has.
    pub const hints = [_][]const u8{ "Small tweed", "Large tweed", "Loud and clean", "Chiming", "British lead", "British master", "Stiff British", "High gain", "Transistors", "Studio bass", "Stadium bass", "British bass", "Big iron bass", "Old transistors", "Modern bass" };
    pub const power = [_]u16{ 15, 45, 85, 30, 100, 100, 100, 100, 90, 40, 300, 100, 120, 200, 300 };
    pub const guitar = [_]Amp{ .prairie, .wheatfield, .salt_flat, .chalk_cliff, .slate, .granite, .lighthouse, .lava_field, .ice_shelf };
    pub const bass = [_]Amp{ .old_harbor, .deep_trench, .peat_bog, .sequoia, .long_canyon, .steel_pier, .wheatfield };
    const count = names.len;
};

// Tubes.

const Triode = struct { mu: f64, ex: f64, kg: f64, kp: f64, kvb: f64 = 300, miller: f64 };
pub const Small = enum { ax7, at7, au7, ay7, sl7 };
fn small(t: Small) Triode {
    return switch (t) {
        .ax7 => .{ .mu = 100, .ex = 1.4, .kg = 1060, .kp = 600, .miller = 140e-12 },
        .at7 => .{ .mu = 60, .ex = 1.35, .kg = 460, .kp = 300, .miller = 90e-12 },
        .au7 => .{ .mu = 21.5, .ex = 1.3, .kg = 1180, .kp = 84, .miller = 50e-12 },
        .ay7 => .{ .mu = 44.2, .ex = 1.113, .kg = 1192, .kp = 410, .miller = 70e-12 },
        .sl7 => .{ .mu = 70, .ex = 1.35, .kg = 1680, .kp = 400, .miller = 200e-12 },
    };
}
/// `ln(1 + exp(x))`, which stays finite.
fn soft(x: f64) f64 {
    return if (x > 40) x else @log(1 + @exp(x));
}
/// The plate current of a triode.
pub fn triode(kind: Small, vg: f64, vp: f64) f64 {
    const t = small(kind);
    if (vp <= 0) return 0;
    const e = vp / t.kp * soft(t.kp * (1 / t.mu + vg / @sqrt(t.kvb + vp * vp)));
    return 2 * math.pow(f64, e, t.ex) / t.kg;
}

/// Output tubes: their constants, and how many watts one may turn into heat.
pub const Bottle = enum {
    v6,
    l6,
    l84,
    l34,
    big,
    kt,
    pub const names = [_][]const u8{ "6V6", "6L6", "EL84", "EL34", "6550", "KT88" };
    const Data = struct { mu: f64, ex: f64, kg: f64, kp: f64, kvb: f64, watts: f64 };
    pub fn data(b: Bottle) Data {
        return switch (b) {
            .v6 => .{ .mu = 10.7, .ex = 1.31, .kg = 1672, .kp = 41.2, .kvb = 12.7, .watts = 14 },
            .l6 => .{ .mu = 8.7, .ex = 1.35, .kg = 1460, .kp = 48, .kvb = 12, .watts = 30 },
            .l84 => .{ .mu = 21.3, .ex = 1.24, .kg = 402, .kp = 111, .kvb = 17.9, .watts = 12 },
            .l34 => .{ .mu = 11, .ex = 1.35, .kg = 650, .kp = 60, .kvb = 24, .watts = 25 },
            .big => .{ .mu = 7.9, .ex = 1.35, .kg = 890, .kp = 60, .kvb = 24, .watts = 42 },
            .kt => .{ .mu = 8.8, .ex = 1.35, .kg = 730, .kp = 32, .kvb = 16, .watts = 42 },
        };
    }
    /// What the grid lets through, for a grid at this share of the screen's voltage,
    /// before the plate has its say.
    fn passes(b: Bottle, share: f64) f64 {
        const t = b.data();
        return 2 * math.pow(f64, soft(t.kp * (1 / t.mu + share)) / t.kp, t.ex) / t.kg;
    }
    pub fn current(b: Bottle, vg: f64, vs: f64, vp: f64) f64 {
        const t = b.data();
        if (vp <= 0) return 0;
        return math.pow(f64, vs, t.ex) * b.passes(vg / vs) * math.atan(vp / t.kvb);
    }
    /// The grid voltage at which it draws this much at rest.
    fn biasFor(b: Bottle, want: f64, vs: f64, vp: f64) f64 {
        var low = -vs;
        var high: f64 = 0;
        for (0..44) |_| {
            const mid = (low + high) / 2;
            if (b.current(mid, vs, vp) > want) high = mid else low = mid;
        }
        return (low + high) / 2;
    }
};

// Circuits, as lists of parts.

/// From one stage to the grid of the next: a capacitor, a resistor, a knob and a
/// resistor to ground. `bright` is the capacitor that passes the treble around them.
const Link = struct {
    c: f64 = 0,
    series: f64 = 0,
    pot: f64 = 0,
    bright: f64 = 0,
    shunt: f64 = 1e6,
    stopper: f64 = 0,
};
const Stage = struct {
    link: Link = .{},
    kind: union(enum) {
        /// `ck` is the capacitor beside the cathode resistor, if there is one.
        /// `follow` is the resistor of a cathode follower behind the plate.
        tube: struct { tube: Small = .ax7, rp: f64 = 100e3, rk: f64 = 1500, ck: f64 = 0, vb: f64 = 300, follow: f64 = 0 },
        /// An amplifier of transistors between two rails, bent a little to one side.
        solid: struct { gain: f64, rail: f64 = 14, skew: f64 = 0 },
    },
};
const Front = struct {
    stages: []const Stage,
    /// After how many of them the tone network stands.
    stack: usize,
    /// Which link has the knob GAIN.
    gain: usize = 1,
};
const Fmv = struct { ct: f64, cb: f64, cm: f64, slope: f64, treble: f64 = 250e3, bass: f64 = 1e6, mid: f64 = 25e3, loss: f64 = 1 };
const Tone = union(enum) {
    /// The usual one, with three knobs that pull on each other.
    three: Fmv,
    /// One knob, from a capacitor to ground to one past the volume.
    one: struct { bright: f64, dark: f64, pot: f64 },
    /// Bass and treble apart, and a coil for the middle at so many hertz.
    two: struct { top: f64 = 220e3, bottom: f64 = 22e3, pot: f64 = 1e6, c1: f64 = 470e-12, c2: f64 = 4.7e-9, c3: f64 = 220e-12, c4: f64 = 2.2e-9, apart: f64 = 150e3, mid: f64 = 800 },
    /// Filters around amplifiers, which leave everything as it was in the middle.
    active: struct { low: f64, mid: f64, high: f64, loss: f64 = 1 },
};
const Splitter = struct {
    kind: enum { tail, split } = .tail,
    tube: Small = .ax7,
    ra: f64 = 82e3,
    rb: f64 = 100e3,
    rk: f64 = 470,
    tail: f64 = 10e3,
    vb: f64 = 380,
};
const Power = union(enum) {
    tubes: struct {
        splitter: Splitter,
        bottle: Bottle,
        /// How many on each side.
        side: f64 = 1,
        plate: f64,
        screen: f64,
        /// The load from plate to plate.
        load: f64,
        /// What share of their heat they make at rest.
        rest: f64 = 0.65,
        /// The resistor that biases them by their own current, for all together.
        cathode: f64 = 0,
        /// From the splitter to the grids.
        c: f64 = 22e-9,
        leak: f64 = 220e3,
        /// What drives the grids, if it is not the splitter itself.
        driver: f64 = 60e3,
        /// How much of the voltage on half the winding is led back.
        back: f64 = 0,
        /// A capacitor between both sides of the splitter, with a knob in front of it,
        /// takes treble where there is no feedback for PRESENCE.
        cut: f64 = 0,
        iron: Iron = .{},
    },
    solid: struct { gain: f64, rail: f64, load: f64 = 8, damping: f64 = 0.05, iron: Iron = .{ .low = 1, .full = 1, .top = 60000 } },
};
/// The output transformer: where its winding is no more than the load, from which
/// tone down it is full at full power, and where it ends at the top.
const Iron = struct { low: f64 = 22, full: f64 = 34, top: f64 = 30000 };
pub const Supply = struct {
    ohms: f64,
    farad: f64,
    pub const names = [_][]const u8{ "Stiff", "Silicon", "GZ34", "5U4", "5Y3" };
    pub fn of(i: usize) Supply {
        return switch (i) {
            0 => .{ .ohms = 2, .farad = 400e-6 },
            1 => .{ .ohms = 130, .farad = 50e-6 },
            2 => .{ .ohms = 200, .farad = 40e-6 },
            3 => .{ .ohms = 320, .farad = 32e-6 },
            else => .{ .ohms = 500, .farad = 16e-6 },
        };
    }
};

fn tube(comptime link: Link, comptime rp: f64, comptime rk: f64, comptime ck: f64, comptime vb: f64, comptime follow: f64) Stage {
    return .{ .link = link, .kind = .{ .tube = .{ .rp = rp, .rk = rk, .ck = ck, .vb = vb, .follow = follow } } };
}
fn other(comptime kind: Small, comptime link: Link, comptime rp: f64, comptime rk: f64, comptime ck: f64, comptime vb: f64) Stage {
    return .{ .link = link, .kind = .{ .tube = .{ .tube = kind, .rp = rp, .rk = rk, .ck = ck, .vb = vb } } };
}
fn solid(comptime link: Link, comptime gain: f64, comptime skew: f64) Stage {
    return .{ .link = link, .kind = .{ .solid = .{ .gain = gain, .skew = skew } } };
}
const jack = Link{ .shunt = 1e6, .stopper = 34e3 };
const most_stages = 5;

fn frontOf(a: Amp) Front {
    return switch (a) {
        inline else => |x| comptime frontFor(x),
    };
}
fn frontFor(comptime a: Amp) Front {
    return switch (a) {
        .prairie => .{ .stack = 1, .stages = &.{ other(.ay7, jack, 100e3, 1640, 12.5e-6, 250), tube(.{ .c = 100e-9, .pot = 1e6 }, 100e3, 1500, 25e-6, 250, 0) } },
        .wheatfield => .{ .stack = 2, .stages = &.{ other(.ay7, jack, 100e3, 1640, 125e-6, 320), tube(.{ .c = 20e-9, .series = 270e3, .pot = 1e6, .bright = 100e-12, .shunt = 270e3 }, 100e3, 820, 0, 320, 100e3) } },
        .salt_flat => .{ .stack = 1, .stages = &.{ tube(jack, 100e3, 1500, 25e-6, 270, 0), tube(.{ .pot = 1e6, .bright = 120e-12 }, 100e3, 1640, 12.5e-6, 270, 0), tube(.{ .c = 20e-9, .series = 3.3e6, .bright = 10e-12, .shunt = 220e3 }, 100e3, 1640, 12.5e-6, 270, 0) } },
        .chalk_cliff => .{ .stack = 2, .stages = &.{ tube(jack, 220e3, 3000, 12.5e-6, 275, 0), tube(.{ .c = 500e-12, .pot = 500e3, .bright = 100e-12 }, 100e3, 1500, 0, 275, 56e3) } },
        .slate => .{ .stack = 2, .stages = &.{ tube(jack, 100e3, 820, 0.68e-6, 320, 0), tube(.{ .c = 2.2e-9, .series = 470e3, .pot = 1e6, .bright = 430e-12, .shunt = 470e3 }, 100e3, 820, 0, 320, 100e3) } },
        .granite => .{ .stack = 3, .stages = &.{ tube(jack, 100e3, 2700, 0.68e-6, 300, 0), tube(.{ .c = 22e-9, .series = 470e3, .pot = 1e6, .bright = 320e-12 }, 100e3, 10e3, 0, 300, 0), tube(.{ .c = 22e-9, .series = 470e3, .bright = 470e-12, .shunt = 470e3 }, 100e3, 820, 0, 300, 100e3) } },
        .lighthouse => .{ .stack = 2, .stages = &.{ tube(jack, 220e3, 2200, 25e-6, 300, 0), tube(.{ .c = 22e-9, .series = 220e3, .pot = 500e3, .bright = 220e-12 }, 220e3, 2200, 1e-6, 300, 0), tube(.{ .series = 820e3, .shunt = 220e3 }, 100e3, 2200, 0, 300, 0) } },
        .lava_field => .{ .stack = 5, .stages = &.{ tube(jack, 220e3, 1800, 1e-6, 360, 0), tube(.{ .c = 20e-9, .series = 470e3, .pot = 500e3, .bright = 470e-12 }, 100e3, 1800, 1e-6, 350, 0), tube(.{ .c = 20e-9, .series = 470e3 }, 100e3, 39e3, 0, 350, 0), tube(.{ .c = 20e-9, .shunt = 330e3, .stopper = 220e3 }, 220e3, 1800, 1e-6, 360, 100e3), tube(.{ .c = 1e-6, .series = 100e3, .shunt = 1500 }, 220e3, 2200, 25e-6, 378, 100e3) } },
        .ice_shelf => .{ .stack = 1, .stages = &.{ solid(jack, 10, 0), solid(.{ .c = 100e-9, .pot = 100e3, .bright = 220e-12 }, 320, 0) } },
        .old_harbor => .{ .stack = 2, .stages = &.{ other(.sl7, jack, 470e3, 3900, 25e-6, 300), other(.sl7, .{ .c = 47e-9, .pot = 1e6 }, 220e3, 3300, 25e-6, 300), other(.sl7, .{}, 220e3, 3300, 25e-6, 300) } },
        .deep_trench => .{ .stack = 2, .stages = &.{ tube(jack, 100e3, 1500, 25e-6, 300, 0), tube(.{ .c = 47e-9, .pot = 1e6, .bright = 47e-12 }, 100e3, 1500, 0, 300, 0), tube(.{ .series = 470e3, .shunt = 470e3 }, 100e3, 1500, 25e-6, 300, 0) } },
        .peat_bog => .{ .stack = 2, .stages = &.{ tube(jack, 100e3, 820, 250e-6, 320, 0), tube(.{ .c = 22e-9, .series = 470e3, .pot = 1e6, .shunt = 470e3 }, 100e3, 820, 0, 320, 100e3) } },
        .sequoia => .{ .stack = 2, .stages = &.{ tube(jack, 100e3, 1500, 25e-6, 300, 0), tube(.{ .c = 47e-9, .pot = 1e6, .bright = 47e-12 }, 100e3, 1500, 25e-6, 300, 0), tube(.{ .series = 1e6, .shunt = 220e3 }, 100e3, 1500, 25e-6, 300, 0) } },
        .long_canyon => .{ .stack = 1, .stages = &.{ solid(jack, 9, 0.18), solid(.{ .c = 1e-6, .pot = 100e3 }, 450, 0.12) } },
        .steel_pier => .{ .stack = 1, .stages = &.{ solid(jack, 5, 0), solid(.{ .c = 1e-6, .pot = 100e3 }, 220, 0) } },
    };
}
pub fn toneOf(a: Amp) Tone {
    return switch (a) {
        .prairie => .{ .one = .{ .bright = 500e-12, .dark = 4.7e-9, .pot = 1e6 } },
        .wheatfield => .{ .three = .{ .ct = 250e-12, .cb = 20e-9, .cm = 20e-9, .slope = 56e3 } },
        .salt_flat => .{ .three = .{ .ct = 250e-12, .cb = 100e-9, .cm = 47e-9, .slope = 100e3, .bass = 250e3, .mid = 10e3 } },
        // It has no knob for the middle, but a resistor of 10k, which is where MID is
        // half way up.
        .chalk_cliff => .{ .three = .{ .ct = 50e-12, .cb = 22e-9, .cm = 22e-9, .slope = 100e3, .treble = 1e6, .mid = 20e3 } },
        .slate => .{ .three = .{ .ct = 500e-12, .cb = 22e-9, .cm = 22e-9, .slope = 33e3 } },
        .granite => .{ .three = .{ .ct = 470e-12, .cb = 22e-9, .cm = 22e-9, .slope = 33e3, .treble = 220e3 } },
        .lighthouse => .{ .three = .{ .ct = 220e-12, .cb = 47e-9, .cm = 22e-9, .slope = 100e3, .mid = 50e3 } },
        .lava_field => .{ .three = .{ .ct = 470e-12, .cb = 20e-9, .cm = 20e-9, .slope = 47e3 } },
        .ice_shelf => .{ .three = .{ .ct = 330e-12, .cb = 47e-9, .cm = 33e-9, .slope = 82e3, .bass = 250e3, .mid = 10e3 } },
        .old_harbor => .{ .two = .{ .mid = 500 } },
        .deep_trench => .{ .two = .{ .top = 220e3, .c1 = 560e-12, .c2 = 5.6e-9, .c3 = 150e-12, .c4 = 1.5e-9, .mid = 800 } },
        .peat_bog => .{ .three = .{ .ct = 250e-12, .cb = 22e-9, .cm = 22e-9, .slope = 56e3 } },
        .sequoia => .{ .three = .{ .ct = 250e-12, .cb = 100e-9, .cm = 22e-9, .slope = 100e3, .mid = 10e3 } },
        .long_canyon => .{ .two = .{ .bottom = 33e3, .c1 = 1e-9, .c2 = 10e-9, .c3 = 330e-12, .c4 = 3.3e-9, .mid = 320 } },
        .steel_pier => .{ .active = .{ .low = 70, .mid = 500, .high = 3500, .loss = 0.35 } },
    };
}
fn powerOf(a: Amp) Power {
    const british = Splitter{};
    return switch (a) {
        .prairie => .{ .tubes = .{ .splitter = .{ .kind = .split, .ra = 56e3, .rb = 56e3, .rk = 1500, .vb = 250 }, .bottle = .v6, .plate = 350, .screen = 295, .load = 8000, .rest = 1.0, .cathode = 250, .c = 100e-9, .driver = 25e3, .iron = .{ .low = 45, .full = 70, .top = 16000 } } },
        .wheatfield => .{ .tubes = .{ .splitter = british, .bottle = .l6, .plate = 430, .screen = 425, .load = 4000, .rest = 0.6, .c = 100e-9, .back = 0.007, .iron = .{ .low = 28, .full = 45, .top = 24000 } } },
        .salt_flat => .{ .tubes = .{ .splitter = .{ .tube = .at7, .tail = 22e3, .vb = 420 }, .bottle = .l6, .side = 2, .plate = 455, .screen = 450, .load = 2000, .rest = 0.55, .c = 100e-9, .driver = 25e3, .back = 0.0093 } },
        .chalk_cliff => .{ .tubes = .{ .splitter = .{ .ra = 100e3, .rb = 100e3, .rk = 1200, .tail = 47e3, .vb = 300 }, .bottle = .l84, .side = 2, .plate = 325, .screen = 310, .load = 4000, .rest = 1.15, .cathode = 47, .c = 100e-9, .cut = 4.7e-9, .iron = .{ .low = 32, .full = 50, .top = 22000 } } },
        .slate => .{ .tubes = .{ .splitter = british, .bottle = .l34, .side = 2, .plate = 470, .screen = 465, .load = 1700, .back = 0.0132 } },
        .granite => .{ .tubes = .{ .splitter = british, .bottle = .l34, .side = 2, .plate = 465, .screen = 455, .load = 1700, .rest = 0.7, .back = 0.0046 } },
        .lighthouse => .{ .tubes = .{ .splitter = .{ .tube = .at7, .ra = 91e3, .tail = 22e3, .vb = 400 }, .bottle = .l34, .side = 2, .plate = 480, .screen = 470, .load = 1900, .rest = 0.6, .c = 47e-9, .driver = 25e3, .back = 0.014, .iron = .{ .low = 10, .full = 20, .top = 45000 } } },
        .lava_field => .{ .tubes = .{ .splitter = british, .bottle = .l6, .side = 2, .plate = 480, .screen = 475, .load = 1900, .rest = 0.6, .back = 0.006 } },
        .ice_shelf => .{ .solid = .{ .gain = 9, .rail = 38 } },
        .old_harbor => .{ .tubes = .{ .splitter = .{ .kind = .split, .tube = .sl7, .ra = 47e3, .rb = 47e3, .rk = 2200, .vb = 320 }, .bottle = .l6, .plate = 420, .screen = 400, .load = 6600, .c = 100e-9, .driver = 20e3, .back = 0.03, .iron = .{ .low = 14, .full = 28, .top = 22000 } } },
        .deep_trench => .{ .tubes = .{ .splitter = .{ .tube = .at7, .ra = 68e3, .rb = 75e3, .tail = 22e3, .vb = 430 }, .bottle = .big, .side = 3, .plate = 680, .screen = 350, .load = 1700, .rest = 0.42, .c = 220e-9, .leak = 100e3, .driver = 1500, .back = 0.012, .iron = .{ .low = 7, .full = 18, .top = 35000 } } },
        .peat_bog => .{ .tubes = .{ .splitter = british, .bottle = .l34, .side = 2, .plate = 470, .screen = 465, .load = 1700, .back = 0.0132 } },
        .sequoia => .{ .tubes = .{ .splitter = .{ .tube = .at7, .tail = 22e3, .vb = 420 }, .bottle = .big, .side = 1, .plate = 560, .screen = 450, .load = 3300, .rest = 0.6, .c = 100e-9, .driver = 20e3, .back = 0.018, .iron = .{ .low = 8, .full = 18, .top = 45000 } } },
        .long_canyon => .{ .solid = .{ .gain = 18, .rail = 57, .damping = 0.12 } },
        .steel_pier => .{ .solid = .{ .gain = 21, .rail = 70, .damping = 0.02 } },
    };
}
pub fn supplyOf(a: Amp) usize {
    return switch (a) {
        .prairie => 4,
        .wheatfield, .chalk_cliff, .old_harbor => 2,
        .sequoia => 2,
        else => 1,
    };
}
/// The tubes that one of them has, or null for transistors.
pub fn bottleOf(a: Amp) ?Bottle {
    return switch (powerOf(a)) {
        .tubes => |t| t.bottle,
        .solid => null,
    };
}

/// Whether it leads some of its output back, and whether PRESENCE has something to do.
pub fn feedsBack(a: Amp) bool {
    return switch (powerOf(a)) {
        .tubes => |t| t.back > 0,
        .solid => false,
    };
}
pub fn hasPresence(a: Amp) bool {
    return feedsBack(a) or switch (powerOf(a)) {
        .tubes => |t| t.cut > 0,
        .solid => false,
    };
}
/// Whether it has more than one knob for the tone, which is TREBLE.
pub fn hasTones(a: Amp) bool {
    return toneOf(a) != .one;
}
/// How many output tubes it has.
pub fn manyOf(a: Amp) u8 {
    return switch (powerOf(a)) {
        .tubes => |t| @intFromFloat(2 * t.side),
        .solid => 0,
    };
}

// What the circuits do without time, worked out once for everybody.

/// A smooth curve through points at even steps, with its slope.
const Curve = struct {
    const count = 256;
    lo: f64 = -1,
    step: f64 = 1,
    y: [count + 1]f64 = @splat(0),
    m: [count + 1]f64 = @splat(0),
    fn x(c: *const Curve, i: usize) f64 {
        return c.lo + c.step * @as(f64, @floatFromInt(i));
    }
    fn over(lo: f64, hi: f64) Curve {
        return .{ .lo = lo, .step = (hi - lo) / count };
    }
    /// Slopes, in steps, that never overshoot between the points.
    fn finish(c: *Curve) void {
        for (1..count) |i| {
            const a = c.y[i] - c.y[i - 1];
            const b = c.y[i + 1] - c.y[i];
            c.m[i] = if (a * b <= 0) 0 else 2 * a * b / (a + b);
        }
        c.m[0] = 0;
        c.m[count] = 0;
    }
    const Point = struct { y: f64, slope: f64 };
    fn at(c: *const Curve, v: f64) Point {
        const p = (v - c.lo) / c.step;
        // No number ends at the bottom as well.
        if (!(p > 0)) return .{ .y = c.y[0], .slope = 0 };
        if (p >= count) return .{ .y = c.y[count], .slope = 0 };
        const i: usize = @intFromFloat(p);
        const t = p - @as(f64, @floatFromInt(i));
        const a = c.y[i];
        const d = c.y[i + 1] - a;
        const m0 = c.m[i];
        const c3 = m0 + c.m[i + 1] - 2 * d;
        const c2 = d - m0 - c3;
        return .{ .y = a + t * (m0 + t * (c2 + t * c3)), .slope = (m0 + t * (2 * c2 + t * 3 * c3)) / c.step };
    }
};
/// A triode stage. The grid counts from the cathode if a capacitor holds that, and
/// from ground if nothing does.
const Solved = struct {
    /// What comes out beside what stands there at rest, and what the plate draws.
    out: Curve = .{},
    draws: Curve = .{},
    /// The cathode at rest, the plate at rest, what stands behind the output, and
    /// where the grid begins to draw current.
    cathode: f64 = 0,
    plate: f64 = 0,
    zo: f64 = 1,
    grid: f64 = 0,
    /// Behind that, how much it resists.
    drags: f64 = 2000,
};
/// The plate current with a resistor above, and maybe one below, for a grid that
/// counts from ground or from the cathode. `aside` is drawn from the plate as well.
fn through(kind: Small, u: f64, vb: f64, rp: f64, rk: f64, aside: f64) f64 {
    var low: f64 = 0;
    var high = @max(0, vb - aside * rp) / (rp + rk);
    var i = high / 2;
    for (0..60) |_| {
        const vp = vb - (i + aside) * rp - i * rk;
        const f = triode(kind, u - i * rk, vp) - i;
        if (f > 0) low = i else high = i;
        // A step along the slope if it stays between, else the middle.
        const h = 1e-9 + i * 1e-6;
        const g = triode(kind, u - (i + h) * rk, vb - (i + h + aside) * rp - (i + h) * rk) - i - h;
        const next = i - f * h / (g - f);
        const to = if (next > low and next < high) next else (low + high) / 2;
        if (@abs(to - i) < 1e-13 + i * 1e-11) return to;
        i = to;
    }
    return i;
}
const conducts = 2000;
/// A cathode follower on that plate: the plate gives what its grid draws.
fn followed(kind: Small, u: f64, vb: f64, rp: f64, rk: f64, rf: f64, pull: f64) [2]f64 {
    // Halving over the cathode of the follower.
    var low: f64 = 0;
    var high = vb;
    var i: f64 = 0;
    for (0..46) |_| {
        const out = (low + high) / 2;
        // What it has to give, and the grid voltage at which it does.
        const need = out / rf + pull;
        var g0: f64 = -30;
        var g1: f64 = 30;
        for (0..40) |_| {
            const g = (g0 + g1) / 2;
            if (triode(kind, g, vb - out) > need) g1 = g else g0 = g;
        }
        const grid = (g0 + g1) / 2;
        const aside = @max(0, grid + 0.2) / conducts;
        i = through(kind, u, vb, rp, rk, aside);
        const plate = vb - (i + aside) * rp;
        if (plate > out + grid) low = out else high = out;
    }
    return .{ (low + high) / 2, i };
}
fn solve(s: anytype) Solved {
    var r = Solved{};
    const held = s.ck > 0;
    // At rest the grid is at ground.
    const rest = through(s.tube, 0, s.vb, s.rp, s.rk, 0);
    r.cathode = rest * s.rk;
    r.plate = s.vb - rest * s.rp;
    const rk: f64 = if (held) 0 else s.rk;
    // With a capacitor there, the cathode stands above ground.
    const vb = if (held) s.vb - r.cathode else s.vb;
    const at: f64 = if (held) -r.cathode else 0;
    // The grid draws from about where it meets the cathode.
    const meets = through(s.tube, -0.1, vb, s.rp, 0, 0) * rk;
    r.grid = meets - 0.1;
    r.drags = conducts + rk;
    const far = 1.6 * s.vb / small(s.tube).mu + 2;
    r.out = .over(at - far, r.grid + 5);
    r.draws = .over(at - far, r.grid + 5);
    const zero: [2]f64 = if (s.follow > 0) followed(s.tube, at, vb, s.rp, rk, s.follow, 0) else .{ vb - rest * s.rp, rest };
    for (&r.out.y, &r.draws.y, 0..) |*y, *d, k| {
        const u = r.out.x(k);
        const v: [2]f64 = if (s.follow > 0) followed(s.tube, u, vb, s.rp, rk, s.follow, 0) else blk: {
            const i = through(s.tube, u, vb, s.rp, rk, 0);
            break :blk .{ vb - i * s.rp, i };
        };
        y.* = v[0] - zero[0];
        d.* = v[1];
    }
    r.out.finish();
    r.draws.finish();
    // A little current drawn from the output says what stands behind it.
    const pull = 1e-6;
    r.zo = if (s.follow > 0) (zero[0] - followed(s.tube, at, vb, s.rp, rk, s.follow, 100 * pull)[0]) / (100 * pull) else blk: {
        const i = through(s.tube, at, vb, s.rp, rk, pull);
        break :blk (zero[0] - (vb - (i + pull) * s.rp)) / pull;
    };
    return r;
}
/// Both outputs of a phase splitter, one that rises with what comes in and one that
/// falls.
const Halves = struct { up: Curve = .{}, down: Curve = .{} };
fn halve(p: Splitter) Halves {
    var r = Halves{};
    switch (p.kind) {
        // The same current through the plate and the cathode.
        .split => {
            const below = p.rk + p.rb;
            // Its grid is biased from the middle of the two lower resistors.
            const bias = blk: {
                const i = through(p.tube, 0, p.vb, p.ra + p.rb, p.rk, 0);
                break :blk i * p.rb;
            };
            r.up = .over(-bias - 6, p.vb * 0.6);
            r.down = r.up;
            const rest = through(p.tube, bias, p.vb, p.ra, below, 0);
            for (&r.up.y, &r.down.y, 0..) |*u, *d, k| {
                const i = through(p.tube, bias + r.up.x(k), p.vb, p.ra, below, 0) - rest;
                u.* = i * p.rb;
                d.* = -i * p.ra;
            }
        },
        // Two tubes on one tail.
        .tail => {
            const foot = p.rk + p.tail;
            // Where the cathodes stand at rest.
            const tails = struct {
                fn at(q: Splitter, one: f64, two: f64, cathode: f64) [2]f64 {
                    return .{ through(q.tube, one - cathode, q.vb - cathode, q.ra, 0, 0), through(q.tube, two - cathode, q.vb - cathode, q.rb, 0, 0) };
                }
                fn settle(q: Splitter, one: f64, two: f64, r_: f64) [2]f64 {
                    var low: f64 = 0;
                    var high = q.vb;
                    var i: [2]f64 = .{ 0, 0 };
                    for (0..44) |_| {
                        const c = (low + high) / 2;
                        i = at(q, one, two, c);
                        if (i[0] + i[1] > c / r_) low = c else high = c;
                    }
                    return i;
                }
            };
            // The grids stand above the tail, so the bias is what falls over `rk`.
            var low: f64 = 0;
            var high = p.vb / 2;
            for (0..40) |_| {
                const g = (low + high) / 2;
                const i = tails.settle(p, g, g, foot);
                if ((i[0] + i[1]) * p.tail > g) low = g else high = g;
            }
            const g = (low + high) / 2;
            const rest = tails.settle(p, g, g, foot);
            const far = 3.0 * p.vb / small(p.tube).mu;
            r.up = .over(-far, far);
            r.down = r.up;
            for (&r.up.y, &r.down.y, 0..) |*u, *d, k| {
                const i = tails.settle(p, g + r.up.x(k), g, foot);
                d.* = -(i[0] - rest[0]) * p.ra;
                u.* = -(i[1] - rest[1]) * p.rb;
            }
        },
    }
    r.up.finish();
    r.down.finish();
    return r;
}
/// What an output tube lets through, over its grid as a share of the screen.
fn passing(b: Bottle) Curve {
    var c = Curve.over(-3.2 / b.data().mu, 0.12);
    for (&c.y, 0..) |*y, i| y.* = b.passes(c.x(i));
    c.finish();
    return c;
}

const Book = struct {
    stages: [Amp.count][most_stages]Solved,
    halves: [Amp.count]Halves,
    bottles: [Bottle.names.len]Curve,
};
/// Worked out when the first device is made, and not while it plays.
pub fn book() *const Book {
    const kept = struct {
        var data: Book = undefined;
        var state: std.atomic.Value(u8) = .init(0);
        fn one(i: usize) void {
            const a: Amp = @fromBackingInt(@intCast(i));
            for (frontOf(a).stages, 0..) |s, k| switch (s.kind) {
                .tube => |t| data.stages[i][k] = solve(t),
                .solid => {},
            };
            switch (powerOf(a)) {
                .tubes => |t| data.halves[i] = halve(t.splitter),
                .solid => {},
            }
        }
    };
    if (kept.state.load(.acquire) != 2) {
        if (kept.state.cmpxchgStrong(0, 1, .acquire, .acquire) == null) {
            for (&kept.data.bottles, 0..) |*c, i| c.* = passing(@fromBackingInt(@intCast(i)));
            var helpers: [Amp.count]?std.Thread = undefined;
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
/// Rest voltages of a stage, for those who want to compare them.
pub fn resting(a: Amp, stage: usize) struct { plate: f64, cathode: f64, behind: f64 } {
    const s = &book().stages[@backingInt(a)][stage];
    return .{ .plate = s.plate, .cathode = s.cathode, .behind = s.zo };
}

/// How many volts each output stage takes to be loud. Where a preamp meets that of
/// another amplifier, a pad between them makes up for the difference, as a builder
/// would put one there.
fn takes(a: Amp) f64 {
    return switch (a) {
        .prairie => 31,
        .old_harbor => 50,
        .chalk_cliff => 1.2,
        .granite, .wheatfield, .lava_field, .ice_shelf, .long_canyon, .steel_pier => 3.8,
        .salt_flat => 5,
        .slate, .lighthouse, .deep_trench, .peat_bog => 7,
        .sequoia => 11,
    };
}
/// How many watts an output stage makes of a clean tone, as `v` on the wires.
pub fn watts(a: Amp, v: f64) f64 {
    return switch (powerOf(a)) {
        .tubes => |t| v * v * t.plate * t.plate / (t.load / 4),
        .solid => |t| v * v * t.rail * t.rail / t.load,
    };
}

// What moves.

/// A network of resistors and up to four capacitors, solved whenever a knob moves. A
/// capacitor is a resistor beside a source, so what comes out and what the
/// capacitors hold next follow from one small table.
pub const Net = struct {
    const most = 4;
    const points = 9;
    pub const ground = points;
    const Matrix = [points][points + most + 1]f64;
    caps: usize = 0,
    ends: [most][2]usize = undefined,
    g: [most]f64 = @splat(0),
    table: [most + 1][most + 1]f64 = @splat(@splat(0)),
    /// The current that each capacitor's source gives.
    held: [most]f64 = @splat(0),

    const Plan = struct {
        m: Matrix = @splat(@splat(0)),
        used: usize = 0,
        ends: [most][2]usize = undefined,
        farad: [most]f64 = undefined,
        fn join(p: *Plan, a: usize, b: usize, ohms: f64) void {
            p.lead(a, b, 1 / @max(ohms, 1));
        }
        fn lead(p: *Plan, a: usize, b: usize, k: f64) void {
            if (a < points) p.m[a][a] += k;
            if (b < points) p.m[b][b] += k;
            if (a < points and b < points) {
                p.m[a][b] -= k;
                p.m[b][a] -= k;
            }
        }
        fn cap(p: *Plan, a: usize, b: usize, farad: f64) void {
            p.ends[p.used] = .{ a, b };
            p.farad[p.used] = farad;
            p.used += 1;
        }
    };
    /// Point 0 is behind the source, and point 1 is what is heard.
    fn finish(n: *Net, p: *Plan, source: f64, h: f64) void {
        p.join(0, ground, source);
        p.m[0][points] = 1 / @max(source, 1);
        for (0..p.used) |k| {
            const g = 2 * p.farad[k] / h;
            n.g[k] = g;
            p.lead(p.ends[k][0], p.ends[k][1], g);
            for (p.ends[k], [2]f64{ 1, -1 }) |e, sign| if (e < points) {
                p.m[e][points + 1 + k] += sign;
            };
        }
        // Points that nothing touches hold still.
        for (0..points) |i| if (p.m[i][i] == 0) {
            p.m[i][i] = 1;
        };
        const wide = points + 1 + p.used;
        for (0..points) |col| {
            const pivot = 1 / p.m[col][col];
            for (col..wide) |k| p.m[col][k] *= pivot;
            for (0..points) |row| {
                const f = p.m[row][col];
                if (row == col or f == 0) continue;
                for (col..wide) |k| p.m[row][k] -= f * p.m[col][k];
            }
        }
        for (0..p.used + 1) |from| {
            n.table[0][from] = p.m[1][points + from];
            for (0..p.used) |k| {
                const a, const b = p.ends[k];
                n.table[k + 1][from] = (if (a < points) p.m[a][points + from] else 0) - (if (b < points) p.m[b][points + from] else 0);
            }
        }
        n.ends = p.ends;
        n.caps = p.used;
    }
    fn tick(n: *Net, x: f64) f64 {
        const many = n.caps;
        var out: [most + 1]f64 = undefined;
        for (0..many + 1) |i| {
            var y = n.table[i][0] * x;
            for (0..many) |k| y += n.table[i][k + 1] * n.held[k];
            out[i] = y;
        }
        for (0..many) |k| n.held[k] = 2 * n.g[k] * out[k + 1] - n.held[k];
        return out[0];
    }
};
/// How far the knobs of a tone network are up.
pub const Knobs = struct { bass: f64 = 0.5, mid: f64 = 0.5, treble: f64 = 0.5 };
/// A second-order filter for what no network of these does.
const Bell = struct {
    a: [3]f64 = .{ 1, 0, 0 },
    m: [3]f64 = .{ 1, 0, 0 },
    one: f64 = 0,
    two: f64 = 0,
    const Kind = enum { bell, low, high };
    fn set(f: *Bell, kind: Kind, hz: f64, q: f64, db: f64, h: f64) void {
        const a = @exp(db * (math.ln10 / 40.0));
        var g = @tan(math.pi * hz * h);
        var k = 1 / q;
        switch (kind) {
            .bell => k /= a,
            .low => g /= @sqrt(a),
            .high => g *= @sqrt(a),
        }
        f.m = switch (kind) {
            .bell => .{ 1, k * (a * a - 1), 0 },
            .low => .{ 1, k * (a - 1), a * a - 1 },
            .high => .{ a * a, k * (1 - a) * a, 1 - a * a },
        };
        const a1 = 1 / (1 + g * (g + k));
        f.a = .{ a1, g * a1, g * g * a1 };
    }
    fn tick(f: *Bell, x: f64) f64 {
        const v3 = x - f.two;
        const v1 = f.a[0] * f.one + f.a[1] * v3;
        const v2 = f.two + f.a[1] * f.one + f.a[2] * v3;
        f.one = 2 * v1 - f.one;
        f.two = 2 * v2 - f.two;
        return f.m[0] * x + f.m[1] * v1 + f.m[2] * v2;
    }
};
/// The tone network of any of them, behind a stage with this much in front.
pub const Stack = struct {
    net: Net = .{},
    bells: [3]Bell = @splat(.{}),
    many: usize = 0,
    loss: f64 = 1,
    netted: bool = true,
    pub fn set(s: *Stack, tone: Tone, k: Knobs, source: f64, h: f64) void {
        const near = struct {
            /// No wiper reaches the very end.
            fn f(x: f64) f64 {
                return 0.01 + 0.98 * x;
            }
        }.f;
        var p = Net.Plan{};
        s.many = 0;
        s.loss = 1;
        s.netted = true;
        const load = 1e6;
        switch (tone) {
            .three => |t| {
                const treble = near(k.treble);
                const mid = near(k.mid);
                // The knob for the bass is the kind that grows slowly at first.
                const bass = math.pow(f64, k.bass, 2.5);
                p.join(0, 2, t.slope);
                p.cap(0, 3, t.ct);
                p.join(3, 1, (1 - treble) * t.treble);
                p.join(1, 4, treble * t.treble);
                p.cap(2, 4, t.cb);
                p.join(4, 5, bass * t.bass);
                p.join(5, 6, (1 - mid) * t.mid);
                p.join(6, Net.ground, mid * t.mid);
                p.cap(2, 6, t.cm);
                p.join(1, Net.ground, load);
                s.net.finish(&p, source, h);
            },
            .one => |t| {
                // Up is towards the capacitor that goes past the volume.
                const up = near(k.treble);
                p.join(0, 1, 220e3);
                p.cap(0, 2, t.bright);
                p.join(2, 1, (1 - up) * t.pot);
                p.join(1, 3, up * t.pot);
                p.cap(3, Net.ground, t.dark);
                p.join(1, Net.ground, load);
                s.net.finish(&p, source, h);
            },
            .two => |t| {
                // Both knobs have a tenth of their resistance below the middle, where
                // all of it is about even.
                const bass = near(math.pow(f64, k.bass, 3.3));
                const treble = near(math.pow(f64, k.treble, 3.3));
                p.join(0, 2, t.top);
                p.join(2, 3, (1 - bass) * t.pot);
                p.cap(2, 3, t.c1);
                p.join(3, 4, bass * t.pot);
                p.cap(3, 4, t.c2);
                p.join(4, Net.ground, t.bottom);
                p.join(3, 1, t.apart);
                p.cap(0, 5, t.c3);
                p.join(5, 1, (1 - treble) * t.pot);
                p.join(1, 6, treble * t.pot);
                p.cap(6, Net.ground, t.c4);
                p.join(1, Net.ground, load);
                s.net.finish(&p, source, h);
                s.bells[0].set(.bell, t.mid, 0.8, 24 * (k.mid - 0.5), h);
                s.many = 1;
            },
            .active => |t| {
                s.netted = false;
                s.loss = t.loss;
                s.bells[0].set(.low, t.low, 0.7, 30 * (k.bass - 0.5), h);
                s.bells[1].set(.bell, t.mid, 0.7, 24 * (k.mid - 0.5), h);
                s.bells[2].set(.high, t.high, 0.7, 30 * (k.treble - 0.5), h);
                s.many = 3;
            },
        }
    }
    pub fn tick(s: *Stack, x: f64) f64 {
        var y = if (s.netted) s.net.tick(x) else x * s.loss;
        for (s.bells[0..s.many]) |*b| y = b.tick(y);
        return y;
    }
};

/// A speaker as the amplifier sees it, for a load of 1 ohm: the coil, and its cone on
/// a spring as a resonance. `box` says how the cabinet around it tunes it.
pub const Driver = struct { hz: f64, qm: f64 = 6, qe: f64 = 0.9, coil: f64 = 0.7e-3 / 8.0 };

/// What is chosen for one head, and how its knobs stand from 0 to 1. The last four
/// are 1 where the amplifier is as it was built.
pub const Build = struct {
    front: Amp = .slate,
    tone: Amp = .slate,
    power: Amp = .slate,
    bottle: ?Bottle = null,
    supply: usize = 1,
    pub fn eql(a: Build, b: Build) bool {
        return std.meta.eql(a, b);
    }
};
pub const Turns = struct {
    gain: f64 = 0.4,
    tone: Knobs = .{},
    presence: f64 = 0.4,
    master: f64 = 0.5,
    sag: f64 = 1,
    /// From -1 to 1, as colder and hotter.
    bias: f64 = 0,
    back: f64 = 1,
    volts: f64 = 1,
};

/// `x / (1 + x^8)^(1/8)`: straight, and then at the rail at once.
fn railed(x: f64) f64 {
    const a = x * x;
    const b = a * a;
    if (b > 1e30) return math.sign(x);
    return x / @sqrt(@sqrt(@sqrt(1 + b * b)));
}

/// One head. Give it `prepare` when anything but a knob changes, `turn` when one
/// does, and `tick` at every step.
pub const Head = struct {
    build: Build = .{},
    h: f64 = 1.0 / 192000.0,
    many: usize = 0,
    after: usize = 0,
    sign: f64 = 1,
    stages: [most_stages]Live = @splat(.{}),
    stack: Stack = .{},
    /// In front of the splitter.
    entry: f64 = 0,
    entry_corner: f64 = 0,
    master: f64 = 0,
    last: f64 = 1000,
    power: Out = .{},
    pad: f64 = 1,

    const Live = struct {
        solved: ?*const Solved = null,
        gain: f64 = 1,
        rail: f64 = 1,
        skew: f64 = 0,
        shift: f64 = 0,
        link: Link = .{},
        /// The resistance in front of the link, and what the link makes of it.
        from: f64 = 0,
        share: f64 = 1,
        bright: f64 = 1,
        behind: f64 = 0,
        whole: f64 = 1e6,
        dull: f64 = 1,
        miller: f64 = 0,
        rk: f64 = 0,
        ck: f64 = 0,
        // What the capacitors hold.
        coupled: f64 = 0,
        low: f64 = 0,
        grid: f64 = 0,
        cathode: f64 = 0,
        fn set(s: *Live, up: f64, h: f64) void {
            const l = &s.link;
            const top = l.series + (1 - up) * l.pot;
            const bottom = if (l.pot > 0) 1 / (1 / l.shunt + 1 / @max(1, up * l.pot)) else l.shunt;
            s.whole = s.from + top + bottom;
            s.share = bottom / s.whole;
            const beside = (s.from + top) * bottom / s.whole;
            s.bright = if (l.bright > 0 and top > 0) 1 - @exp(-h / (top * bottom / (top + bottom) * l.bright)) else 1;
            s.behind = beside + l.stopper;
            s.dull = 1 - @exp(-h / @max(1e-9, s.behind * s.miller));
        }
        inline fn tick(s: *Live, x: f64, h: f64) f64 {
            const e = x - s.coupled;
            var g = e * s.share;
            if (s.bright < 1) {
                s.low += (e - s.low) * s.bright;
                g = s.low * s.share + (e - s.low);
            }
            const solved = s.solved orelse {
                if (s.link.c > 0) s.coupled += e / s.whole * h / s.link.c;
                s.grid += (g - s.grid) * s.dull;
                const v = s.gain * s.grid / s.rail + s.skew;
                return -s.rail * (railed(v) - s.shift);
            };
            // Above the cathode, the grid draws current through whatever is in front,
            // and charges the capacitor with it. That shuts the tube afterwards.
            const over = g - s.cathode - solved.grid;
            const draws = 0.5 * (over + @sqrt(over * over + 0.01)) / (solved.drags + s.behind);
            if (s.link.c > 0) s.coupled += (e / s.whole + draws) * h / s.link.c;
            s.grid += (g - draws * s.behind - s.grid) * s.dull;
            const u = s.grid - s.cathode;
            if (s.ck > 0) s.cathode += (solved.draws.at(u).y - s.cathode / s.rk) * h / s.ck;
            return solved.out.at(u).y;
        }
    };

    /// Puts it together, and lets everything come to rest.
    pub fn prepare(s: *Head, build: Build, driver: Driver, rate: f64) void {
        const tables = book();
        const front = frontOf(build.front);
        s.* = .{ .build = build, .h = 1 / rate, .many = front.stages.len, .after = front.stack };
        var from: f64 = 10e3;
        for (front.stages, s.stages[0..s.many], 0..) |stage, *live, i| {
            live.* = .{ .link = stage.link, .from = from };
            switch (stage.kind) {
                .tube => |t| {
                    const solved = &tables.stages[@backingInt(build.front)][i];
                    live.solved = solved;
                    live.miller = small(t.tube).miller;
                    live.rk = t.rk;
                    live.ck = t.ck;
                    if (t.ck > 0) live.cathode = solved.cathode;
                    from = solved.zo;
                },
                .solid => |t| {
                    live.gain = t.gain;
                    live.rail = t.rail;
                    live.skew = t.skew;
                    live.shift = railed(t.skew);
                    live.miller = 30e-12;
                    from = 600;
                },
            }
            s.sign = -s.sign;
            if (i + 1 == s.after) {
                s.last = from;
                // Behind the network there is no capacitor to feed.
                from = 40e3;
            }
        }
        s.pad = takes(build.power) / takes(build.front);
        s.power.prepare(build, driver, rate);
    }
    pub fn turn(s: *Head, t: Turns) void {
        const front = frontOf(s.build.front);
        // A knob for loudness grows slowly at first.
        const gain = math.pow(f64, t.gain, 2.5);
        for (s.stages[0..s.many], 0..) |*live, i| live.set(if (i == front.gain) gain else 1, s.h);
        s.stack.set(toneOf(s.build.tone), t.tone, s.last, s.h);
        s.master = math.pow(f64, t.master, 2);
        s.entry_corner = 1 - @exp(-math.tau * 6 * s.h);
        s.power.turn(t);
    }
    pub const Heard = struct { air: f64, wire: f64 };
    /// What the cone does, and what is on its wires, both about 1 at full power.
    pub fn tick(s: *Head, x: f64) Heard {
        var y = x;
        for (s.stages[0..s.many], 0..) |*live, i| {
            y = live.tick(y, s.h);
            if (i + 1 == s.after) y = s.stack.tick(y);
        }
        // Less supply is less room in every stage.
        s.entry += (y - s.entry) * s.entry_corner;
        return s.power.tick((y - s.entry) * s.master * s.pad * s.sign * s.power.fed);
    }
};

/// The output stage with its supply, its transformer and the speaker on it.
const Out = struct {
    solid: bool = false,
    halves: *const Halves = undefined,
    passes: *const Curve = undefined,
    h: f64 = 1,
    gain: f64 = 1,
    rail: f64 = 1,
    damping: f64 = 0,
    /// The tubes: how many a side, at which voltage the plate has its say, and how
    /// their current grows with the screen.
    side: f64 = 1,
    knee: f64 = 1,
    ex: f64 = 1.35,
    bias: f64 = 0,
    bias_own: f64 = 0,
    plate0: f64 = 1,
    screen0: f64 = 1,
    rests: f64 = 0,
    cathode: f64 = 0,
    leak: f64 = 220e3,
    driver: f64 = 60e3,
    c: f64 = 22e-9,
    back: f64 = 0,
    back_own: f64 = 0,
    presence: f64 = 0,
    presence_corner: f64 = 0,
    cut: f64 = 0,
    cut_share: f64 = 1,
    cut_corner: f64 = 0,
    smooth: f64 = 0,
    ohms: f64 = 70,
    ohms_own: f64 = 70,
    farad: f64 = 50e-6,
    source: f64 = 1,
    volts: f64 = 1,
    fed: f64 = 1,
    // The load, as conductances and what they hold.
    re: f64 = 1,
    g_coil: f64 = 1,
    g_half: f64 = 1,
    g_cone: f64 = 1,
    g_spring: f64 = 1,
    g_mass: f64 = 1,
    g_wind: f64 = 0,
    g_top: f64 = 0,
    in_series: f64 = 1,
    whole: f64 = 1,
    full: f64 = 1,
    unit: f64 = 1,
    j_coil: f64 = 0,
    j_spring: f64 = 0,
    j_mass: f64 = 0,
    j_wind: f64 = 0,
    j_top: f64 = 0,
    flux: f64 = 0,
    // What moves.
    v: f64 = 0,
    before: f64 = 0,
    held: [2]f64 = @splat(0),
    kept: f64 = 0,
    plate: f64 = 1,
    screen: f64 = 1,
    screened: f64 = 1,
    lifted: f64 = 0,
    count: u2 = 0,

    fn prepare(s: *Out, build: Build, driver: Driver, rate: f64) void {
        const p = powerOf(build.power);
        s.* = .{ .h = 1 / rate };
        var load: f64 = undefined;
        var iron: Iron = undefined;
        switch (p) {
            .solid => |t| {
                s.solid = true;
                s.gain = t.gain;
                s.rail = t.rail;
                s.unit = t.rail;
                s.plate0 = t.rail;
                load = t.load;
                iron = t.iron;
                s.damping = t.damping * load;
            },
            .tubes => |t| {
                const bottle = build.bottle orelse t.bottle;
                const data = bottle.data();
                s.halves = &book().halves[@backingInt(build.power)];
                s.passes = &book().bottles[@backingInt(bottle)];
                s.side = t.side;
                s.knee = data.kvb;
                s.ex = data.ex;
                s.plate0 = t.plate;
                s.screen0 = t.screen;
                s.unit = t.plate;
                s.rests = t.rest * data.watts / t.plate;
                s.bias_own = bottle.biasFor(s.rests, t.screen, t.plate);
                // Other tubes get the cathode resistor that suits them.
                s.cathode = if (t.cathode > 0) -s.bias_own / (2 * t.side * s.rests) else 0;
                s.leak = t.leak;
                s.driver = t.driver;
                s.c = t.c;
                s.back_own = t.back;
                s.cut = t.cut;
                load = t.load / 4;
                iron = t.iron;
                s.lifted = -s.bias_own;
            },
        }
        const rests = 2 * s.side * s.rests;
        const supply = Supply.of(build.supply);
        s.ohms_own = supply.ohms;
        s.farad = supply.farad;
        s.source = s.plate0 + rests * supply.ohms;
        s.plate = s.plate0;
        s.screen = s.screen0;
        s.screened = math.pow(f64, s.screen0, s.ex);
        // The speaker: the wire of its coil is about four fifths of what it is said
        // to have.
        const h = s.h;
        s.re = 0.8 * load;
        const w = math.tau * driver.hz;
        s.g_half = h / (2 * driver.coil * load);
        s.g_coil = s.g_half + 1 / (3 * load);
        s.g_spring = h / 2 * w * driver.qe / s.re;
        s.g_mass = 2 / h * driver.qe / (w * s.re);
        s.g_cone = s.g_spring + s.g_mass + driver.qe / (driver.qm * s.re);
        s.in_series = s.re + 1 / s.g_coil + 1 / s.g_cone;
        s.g_wind = h / 2 * math.tau * iron.low / load;
        s.g_top = 2 / h / (math.tau * iron.top * load);
        s.whole = 1 / s.in_series + s.g_wind + s.g_top;
        s.full = s.unit * 0.85 / (math.tau * iron.full);
    }
    fn turn(s: *Out, t: Turns) void {
        // Down to where hardly anything flows at rest, and up to twice as much.
        s.bias = s.bias_own * t.volts * (1 - (if (t.bias > 0) @as(f64, 0.16) else 0.4) * t.bias);
        s.volts = t.volts;
        s.ohms = @max(1, s.ohms_own * t.sag * t.sag);
        s.back = s.back_own * t.back;
        s.presence = 0.95 * t.presence;
        s.presence_corner = 1 - @exp(-math.tau * 700 * s.h);
        if (s.cut > 0) {
            // What stands behind both plates of the splitter, and the knob.
            const plates = 75e3;
            const knob = 250e3 * t.presence;
            s.cut_share = knob / (plates + knob);
            s.cut_corner = 1 - @exp(-s.h / (s.cut * (plates + knob)));
        }
    }
    const Side = struct { flows: f64, slope: f64, draws: f64 };
    /// One side of the output: what its grid gets through the capacitor, and what the
    /// tubes let through for it.
    inline fn grid(s: *const Out, from: Curve.Point, held: f64, bias: f64) Side {
        const open = from.y - held + bias;
        const root = @sqrt(open * open + 0.25);
        const over = 0.5 * (open + root);
        const draws = over / (1000 + s.driver);
        const p = s.passes.at((open - draws * s.driver) / s.screen);
        const k = s.side * s.screened;
        return .{ .flows = k * p.y, .slope = k * p.slope / s.screen * from.slope * (1 - 0.5 * (1 + open / root) * s.driver / (1000 + s.driver)), .draws = draws };
    }
    pub fn tick(s: *Out, in: f64) Head.Heard {
        const h = s.h;
        var x = in;
        if (s.cut > 0) {
            s.smooth += (in - s.smooth) * s.cut_corner;
            x = s.smooth + (in - s.smooth) * s.cut_share;
        }
        const e = (s.j_mass - s.j_spring) / s.g_cone - s.j_coil / s.g_coil;
        // A core that is full draws more and more.
        const fill = std.math.clamp(s.flux / s.full, -1.25, 1.25);
        const fill2 = fill * fill;
        const history = e / s.in_series - s.j_wind + s.j_top - 24 * fill2 * fill2 * fill2 * s.flux * 2 * s.g_wind / h;
        var v = s.v;
        if (s.solid) {
            const wish = s.rail * s.volts * railed(s.gain * x / (s.rail * s.volts));
            v = (wish + s.damping * history) / (1 + s.damping * s.whole);
        } else {
            if (s.count == 0) {
                s.screened = math.pow(f64, @max(1, s.screen), s.ex);
                s.fed = 0.5 + 0.5 * s.plate / s.plate0;
            }
            s.count +%= 1;
            const straight = s.back * (1 - s.presence);
            const bent = s.back * s.presence * s.kept;
            const bias = if (s.cathode > 0) s.bias - s.bias_own - s.lifted else s.bias;
            var low = -1.6 * s.source;
            var high = 1.6 * s.source;
            // It mostly goes on as it went.
            v = std.math.clamp(2 * v - s.before, low, high);
            s.before = s.v;
            var up: Curve.Point = undefined;
            var down: Curve.Point = undefined;
            var a: Side = undefined;
            var b: Side = undefined;
            var ia: f64 = 0;
            var ib: f64 = 0;
            for (0..12) |_| {
                const u = x - straight * v - bent;
                up = s.halves.up.at(u);
                down = s.halves.down.at(u);
                a = s.grid(up, s.held[0], bias);
                b = s.grid(down, s.held[1], bias);
                const pa, const da = bend((s.plate - v) / s.knee);
                const pb, const db = bend((s.plate + v) / s.knee);
                ia = a.flows * pa;
                ib = b.flows * pb;
                const off = v * s.whole - history - ia + ib;
                if (off > 0) high = v else low = v;
                const slope = s.whole + (a.flows * da + b.flows * db) / s.knee + straight * (a.slope * pa - b.slope * pb);
                const next = v - off / slope;
                const to = if (next > low and next < high) next else (low + high) / 2;
                const moved = @abs(to - v);
                v = to;
                // The next step would be the square of this one.
                if (moved < 1e-4 * s.unit) break;
            }
            s.kept += (v - s.kept) * s.presence_corner;
            for (&s.held, [2]f64{ up.y, down.y }, [2]f64{ a.draws, b.draws }) |*c, from, draws| c.* += ((from - c.*) / (s.leak + s.driver) + draws) * h / s.c;
            const drawn = ia + ib;
            s.plate += (@max(0, s.source * s.volts - s.plate) / s.ohms - drawn) * h / s.farad;
            s.plate = @max(0.1 * s.plate0, s.plate);
            // The screens follow through a resistor and a capacitor of their own.
            s.screen += (s.plate * s.screen0 / s.plate0 - s.screen) * h / 0.012;
            if (s.cathode > 0) s.lifted += (drawn * s.cathode - s.lifted) * h / (s.cathode * 25e-6 * @max(1, 250 / s.cathode));
        }
        if (!std.math.isFinite(v)) v = 0;
        s.v = v;
        const i = (v - e) / s.in_series;
        const coil = (i - s.j_coil) / s.g_coil;
        s.j_coil += 2 * coil * s.g_half;
        const cone = (i - s.j_spring + s.j_mass) / s.g_cone;
        const spring = cone * s.g_spring + s.j_spring;
        const moves = cone * s.g_mass - s.j_mass;
        s.j_spring = spring + cone * s.g_spring;
        s.j_mass = cone * s.g_mass + moves;
        s.j_wind += 2 * v * s.g_wind;
        s.j_top = 2 * v * s.g_top - s.j_top;
        s.flux += v * h;
        s.flux -= s.flux * 3 * h;
        // What pushes the air is what speeds the cone up.
        return .{ .air = moves * s.re / s.unit, .wire = v / s.unit };
    }
    /// How much of its current a plate lets through at this voltage, and the slope.
    inline fn bend(x: f64) [2]f64 {
        if (x <= 0) return .{ 0, 1 };
        return .{ math.atan(x), 1 / (1 + x * x) };
    }
};

/// What the tone network of a build does in the first moment after a click, for the
/// picture on a panel.
pub fn network(front: Amp, tone: Amp, knobs: Knobs, rate: f32, out: []f32) void {
    var from: f64 = 600;
    const f = frontOf(front);
    if (f.stages[f.stack - 1].kind == .tube) from = book().stages[@backingInt(front)][f.stack - 1].zo;
    var s = Stack{};
    s.set(toneOf(tone), knobs, from, 1 / @as(f64, rate));
    for (out, 0..) |*y, i| y.* = @floatCast(s.tick(if (i == 0) 1 else 0));
}
