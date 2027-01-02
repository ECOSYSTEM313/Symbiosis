//! Six original percussion patches built from the instruments' actual DSP.
//! The rack and drum pads use the same cores, with different control voltages.
const std = @import("std");
const synth = @import("synth");
const odd = synth.odd;
const analog = @import("analog");
const x = @import("strike.zig");
const c = @import("pulse_common.zig");
const Control = @import("control.zig");
const noise = @import("tones.zig").noise;

pub const Kick = Voice(Fons, .{ 26, 180, 49 }, .{ 90, 2400, 760 }, .{ "SWEEP", "FALL", "BODY", "BEATER", "LADDER", "LEAN" }, .{ 64, 33, 63, 42, 57, 33 });
pub const Snare = Voice(Resin, .{ 85, 490, 183 }, .{ 55, 1300, 305 }, .{ "TENSION", "COIL", "WIRES", "SNAP", "COLOR", "DAMP" }, .{ 56, 48, 65, 56, 63, 39 });
pub const Clap = Voice(Shale, .{ 360, 3000, 1040 }, .{ 90, 1500, 330 }, .{ "FLAM", "SCATTER", "PALM", "AIR", "COLOR", "ROOM" }, .{ 42, 31, 58, 42, 65, 45 });
pub const Hat = Voice(Pales, .{ 320, 3600, 1440 }, .{ 30, 1300, 105 }, .{ "OPEN", "RATIO", "METAL", "DUST", "COLOR", "GATE" }, .{ 26, 53, 68, 41, 61, 42 });
pub const Cymbal = Voice(Driftwood, .{ 180, 1700, 523 }, .{ 200, 3900, 1670 }, .{ "STICK", "PLACE", "SPLIT", "WASH", "COLOR", "TEETH" }, .{ 69, 43, 57, 62, 64, 39 });
pub const Tom = Voice(Lyrebird, .{ 45, 420, 122 }, .{ 75, 1900, 555 }, .{ "SWEEP", "RATIO", "INDEX", "FOLD", "WOOD", "GATE" }, .{ 39, 32, 41, 29, 48, 54 });

const Strike = struct {
    knobs: [6]f32 = undefined,
    rate: f32 = 48000,
    pitch: f32 = 0,
    decay: f32 = 0,
    velocity: f32 = 0,
    seed: u32 = 0x177dab35,
    clock: u32 = 0,
    time: f32 = 0,
    hiss: [2]f32 = @splat(0),
    fraction: f32 = 0,

    // Keep the exciter bandwidth in the same ballpark at double or
    // quadruple rates. Independent scattering still uses the bare RNG.
    fn air(s: *Strike) f32 {
        const out = std.math.lerp(s.hiss[0], s.hiss[1], s.fraction);
        s.fraction += @min(1, 48000 / s.rate);
        if (s.fraction >= 1) {
            s.fraction -= 1;
            s.hiss = .{ s.hiss[1], s.white() };
        }
        return out;
    }

    fn white(s: *Strike) f32 {
        return noise(&s.seed);
    }
    fn drop(s: *const Strike, seconds: f32) f32 {
        return @exp(-s.time / seconds);
    }
    fn phase(s: *const Strike, ph: *f32, hz: f32) f32 {
        ph.* += @min(0.42, hz / s.rate);
        ph.* -= @floor(ph.*);
        return @sin(std.math.tau * ph.*);
    }
};

fn Voice(comptime Core: type, comptime hz: [3]i32, comptime ms: [3]i32, comptime labels: [6][]const u8, comptime initial: [6]i32) type {
    return c.Voice(struct {
        const Self = @This();
        pub const Params = struct {
            pitch: f64 = hz[2],
            decay: f64 = @as(f64, ms[2]) * 0.001,
            shape: [6]f64 = blk: {
                var values: [6]f64 = undefined;
                for (&values, initial) |*v, n| v.* = @as(f64, @floatFromInt(n)) / 100;
                break :blk values;
            },
            drive: f64 = 0.25,
            level: f64 = 0.8,
        };
        pub const knobs = blk: {
            var controls: [8]Control = undefined;
            controls[0] = x.pitch(hz[0], hz[1], hz[2]);
            controls[1] = x.time("decay", "DECAY MS", ms[0], ms[1], ms[2]);
            for (labels, initial, 0..) |label, v, i| {
                controls[i + 2] = x.percent("shape", label, v);
                controls[i + 2].index = i;
            }
            break :blk controls;
        };
        patch: Core = .{},
        strike: Strike = .{ .seed = 0x21efcba7 + hz[2] },
        envelope: c.Env = .{},
        dc: x.Pole = .{},
        block: f64 = 0,

        pub fn configure(s: *Self, p: *const Params, rate: f64, ratio: f64) void {
            const h = &s.strike;
            h.rate = @floatCast(rate);
            h.pitch = @floatCast(std.math.clamp(p.pitch * ratio, 18, rate * 0.24));
            h.decay = @floatCast(p.decay);
            for (&h.knobs, p.shape) |*v, control| v.* = @floatCast(control);
            // OPEN extends the hold without changing the metallic tuning.
            const life = if (Core == Pales) 0.55 + 1.8 * p.shape[0] else 1;
            s.envelope.set(p.decay * life, rate);
            s.block = x.Pole.amount(12, rate);
        }
        pub fn hit(s: *Self, _: *const Params, velocity: f64) void {
            const h = &s.strike;
            h.velocity = @floatCast(velocity);
            h.clock = 0;
            h.hiss = .{ h.white(), h.white() };
            h.fraction = 0;
            h.time = 0;
            s.envelope.value = 1;
            s.dc = .{};
            s.patch = .{};
            s.patch.start(h);
        }
        pub fn active(s: *const Self) bool {
            return s.envelope.active();
        }
        pub fn tick(s: *Self, _: *const Params) f64 {
            const h = &s.strike;
            h.time = @as(f32, @floatFromInt(h.clock)) / h.rate;
            h.clock += 1;
            // The room decay starts on the last contact, even with wide
            // flams and the shortest possible decay setting.
            const env = if (Core == Shale and h.time < s.patch.contacts[3]) 1 else s.envelope.next();
            const sample = s.patch.sound(h);
            return s.dc.high(sample, s.block) * env;
        }
    });
}

// Fons4 asymmetric ladder. Two pitch capacitors snap and settle at separate
// rates. The beater gets through before the filter closes over the head.
const Fons = struct {
    ladder: odd.Trapezoid = .{},
    phase: f32 = 0,
    rim: f32 = 0,
    fn start(_: *Fons, _: *Strike) void {}
    fn sound(s: *Fons, h: *Strike) f32 {
        const sweep, const fall, const body, const beater, const ladder, const lean = h.knobs;
        const click = h.drop(0.0012);
        const bend = h.drop(0.004 + 0.041 * fall * fall);
        const hz = h.pitch * (1 + sweep * (2.5 * bend + 4.1 * click) * (0.5 + h.velocity));
        const main = h.phase(&s.phase, hz);
        const shell = h.phase(&s.rim, hz * 1.62);
        const hit = h.air() * beater * click;
        const tone = main * (0.37 + 0.6 * body) + 0.25 * shell * h.drop(0.034);
        const corner = h.pitch * (3.5 + 4 * body) + 3600 * click * h.velocity;
        const filtered = s.ladder.tick(tone + hit, corner, 0.11 + 0.43 * ladder, ladder, 2 * lean - 1, h.rate);
        const out = filtered + 0.21 * tone + 0.55 * hit;
        return @floatCast(analog.ba662.tick(out, 0.025 + 0.06 * ladder, 1.03));
    }
};

// Resin's diode-loaded coil takes a short voltage pulse. The wire band
// from Mangrove opens in sympathy with the motion of the two heads.
const Resin = struct {
    coil: odd.Coil = .{},
    wire: odd.VariableQ = .{},
    low: f32 = 0,
    high: f32 = 0,
    fn start(_: *Resin, _: *Strike) void {}
    fn sound(s: *Resin, h: *Strike) f32 {
        const tension, const coil, const wires, const snap, const color, const damp = h.knobs;
        const strike = h.drop(0.0017);
        const push = h.drop(0.013 + 0.009 * tension);
        const hz = h.pitch * (1 + tension * push * (0.31 + 0.21 * h.velocity));
        const skin = h.phase(&s.low, hz) + 0.57 * h.phase(&s.high, hz * (1.36 + 0.48 * tension)) * h.drop(0.065);
        const ring = s.coil.tick(1.35 * h.drop(0.00059), 2.18 * hz, 0.985 - 0.14 * damp, 0.86, .capacitor, h.rate);
        const n = h.air();
        const band = s.wire.tick(n, 950 + 5950 * color, 0.42 + 0.16 * snap, 0.14, 0.27, h.rate);
        const brush = (0.78 * band.band + 0.46 * band.high) * (0.47 + 0.32 * @abs(skin) + 0.34 * @abs(ring));
        const stroke = 0.47 * skin * h.drop(0.22 - 0.18 * damp) + coil * ring;
        return stroke + wires * brush * 1.52 + snap * strike * (0.75 * n + 0.46 * skin);
    }
};

// Four palm contacts at independently scattered times. The side band shadows
// the broad hand resonance, and Toad collects light from the individual slaps.
const Shale = struct {
    palms: odd.DiodeBand = .{},
    room: odd.LightGate = .{},
    contacts: [4]f32 = undefined,
    fn start(s: *Shale, h: *Strike) void {
        const width = 0.0035 + 0.022 * h.knobs[0];
        s.contacts[0] = 0;
        for (1..4) |i| s.contacts[i] = s.contacts[i - 1] + width * (1 + 0.48 * h.knobs[1] * h.white());
    }
    fn sound(s: *Shale, h: *Strike) f32 {
        _, _, const palm, const air, const color, const room = h.knobs;
        var burst: f32 = 0;
        for (s.contacts, [_]f32{ 0.67, 0.84, 0.72, 1.22 }) |at, gain| {
            if (h.time >= at) burst += gain * @exp((at - h.time) / (0.0025 + 0.002 * palm));
        }
        const n = h.air();
        const body = s.palms.tick(n, h.pitch, 0.21 + 0.46 * palm, .band, .{
            .hz = h.pitch * (1.34 + 1.79 * color),
            .sharp = 0.85 + color * 1.5,
            .mix = 0.76,
        }, h.rate);
        const bloom = s.room.tick(body + 0.21 * h.white(), @min(1, burst * 3), h.pitch * 0.61, 0.47, h.rate);
        return (body * 1.79 + 0.31 * air * n) * burst + room * 1.81 * bloom;
    }
};

// The Pales3 optical gate sees the sum and difference products from two
// oscillators. The second carrier is deliberately off the harmonic series.
const Pales = struct {
    fm: synth.Complex = .{},
    gate: synth.Lpg = .{},
    high: odd.Pair2 = .{},
    other: f32 = 0,
    fn start(s: *Pales, h: *Strike) void {
        s.gate.strike(0.82 + 0.18 * h.velocity);
        s.other = 0.15 * h.white();
    }
    fn sound(s: *Pales, h: *Strike) f32 {
        const open, const ratio, const metal, const dust, const color, const gate = h.knobs;
        const params = synth.Complex.Params{
            .ratio = 5.2 + 19 * ratio,
            .fm = 0.16 + 0.53 * metal,
            .am = 0.68,
            .wave = .triangle,
            .shape = 0.31,
            .model = .triangle,
            .fold = 0.22 * metal,
        };
        const carrier = s.fm.tick(&params, h.pitch, 0, h.rate)[0];
        const product = carrier * h.phase(&s.other, h.pitch * (1.47 + 2.11 * ratio));
        const n = product * (0.51 + 1.24 * metal) + h.air() * dust * 0.83;
        const edge = s.high.tick(n, odd.tangent(2400 + 5700 * color, h.rate), 1.28);
        const hold = h.drop(h.decay * (0.11 + open * open * 1.2));
        const lamp = synth.Lpg.Params{ .decay = h.decay * (1.65 + 4 * open), .reso = gate * 0.68 };
        return s.gate.tick(&lamp, @splat(1.83 * edge.high + 0.43 * edge.band), hold, h.rate)[0];
    }
};

// Driftwood's plate, with two slightly different frequencies per mode.
// A separate wash excites the Icicle lattice as the initial blow disperses.
const Driftwood = struct {
    plate: synth.Modal = .{},
    wash: odd.Lattice = .{},
    upper: odd.Pair2 = .{},
    fn plateOf(h: *const Strike) synth.Modal.Params {
        const stick, const place, const split, _, const color, _ = h.knobs;
        return .{
            .body = .plate,
            .spread = 0,
            .hard = 0.54 + 0.44 * stick,
            .weight = 0.18 + 0.55 * h.velocity,
            .place = 0.05 + place * 0.85,
            .ring = 2.8 * h.decay,
            .damp = 0.64 - color * 0.58,
            .split = split,
        };
    }
    fn start(s: *Driftwood, h: *Strike) void {
        s.plate.strike(&plateOf(h), h.pitch, 0.55 + 0.45 * h.velocity, h.rate);
    }
    fn sound(s: *Driftwood, h: *Strike) f32 {
        const stick, _, _, const wash, const color, const teeth = h.knobs;
        const bell = s.plate.tick(&plateOf(h), h.pitch, 0, h.rate)[0];
        const edge = s.upper.tick(h.air(), odd.tangent(1800 + 5100 * color, h.rate), 1.33);
        const spray = edge.high + 0.38 * edge.band;
        const diffuse = s.wash.tick(spray, 2.7 * h.pitch, 0.12 + 0.87 * teeth, 0.32 + 0.51 * teeth, h.rate);
        const bloom = 1 - 0.85 * h.drop(0.021);
        return 0.22 * bell + wash * bloom * (0.27 * spray + 0.28 * diffuse) + 0.43 * stick * spray * h.drop(0.006);
    }
};

// The first few cycles of Lyrebird carry a strike-dependent fold and FM
// index. The Pales3 cell then closes over the carrier and short wooden knock.
const Lyrebird = struct {
    fm: synth.Complex = .{},
    gate: synth.Lpg = .{},
    wood: odd.Coil = .{},
    fn start(s: *Lyrebird, h: *Strike) void {
        s.gate.strike(0.86 + 0.14 * h.velocity);
    }
    fn sound(s: *Lyrebird, h: *Strike) f32 {
        const sweep, const ratio, const index, const fold, const wood, const gate = h.knobs;
        const bend = h.drop(0.028);
        const transient = h.drop(0.009);
        const params = synth.Complex.Params{
            .ratio = 5.4 + 17.2 * ratio,
            .fm = index * (0.036 + bend * h.velocity * 0.49),
            .fold = fold * (0.051 + 0.46 * transient),
            .shape = wood * 0.12,
            .model = .parallel,
        };
        const carrier = s.fm.tick(&params, h.pitch * (1 + sweep * 0.86 * bend), 0, h.rate)[0];
        const knock = s.wood.tick((h.air() + 0.4) * transient, 4.2 * h.pitch, 0.78, 0.27, .capacitor, h.rate);
        const lamp = synth.Lpg.Params{ .decay = h.decay * (0.6 + gate * 2.8), .reso = gate * 0.37 };
        return s.gate.tick(&lamp, @splat(carrier + wood * knock), bend, h.rate)[0];
    }
};

const models = .{ Kick, Snare, Clap, Hat, Cymbal, Tom };
const expect = std.testing.expect;

test "Foundry instruments respond to velocity, reset exactly and retire quietly" {
    inline for (models) |T| {
        var a = T{};
        a.prepare(24000);
        a.trigger(0);
        try expect(!a.isActive());
        a.trigger(1);
        var head: [1200]f64 = undefined;
        var full: f64 = 0;
        var peak: f64 = 0;
        for (&head) |*v| {
            v.* = a.next();
            full += v.* * v.*;
            peak = @max(peak, @abs(v.*));
        }
        try expect(peak > 0.2 and peak < 0.81);
        var last: f64 = 0;
        for (0..4 * 24000) |_| {
            if (!a.isActive()) break;
            last = a.next();
            try expect(@abs(last) <= 1);
        }
        try expect(!a.isActive() and a.next() == 0 and @abs(last) < 0.001);
        a.reset();
        a.trigger(1);
        for (head) |v| try std.testing.expectEqual(v, a.next());
        a.reset();
        a.trigger(0.35);
        var soft: f64 = 0;
        for (head) |_| {
            const v = a.next();
            soft += v * v;
        }
        try expect(soft > 0 and soft < 0.4 * full);
    }
}

test "Foundry six panel controls on each patch change the actual sound" {
    inline for (models) |T| {
        var a = T{};
        a.prepare(24000);
        a.trigger(1);
        var baseline: [2400]f64 = undefined;
        for (&baseline) |*v| v.* = a.next();
        for (0..6) |i| {
            var p = T.Parameters{};
            p.shape[i] = 0.97;
            a.setParameters(p);
            a.reset();
            a.trigger(1);
            var energy: f64 = 0;
            for (baseline) |v| {
                const diff = v - a.next();
                energy += diff * diff;
            }
            errdefer std.debug.print("{s}: {d}\n", .{ T.controls[2 + i].name, energy });
            try expect(energy > 0.0001);
        }
    }
}

test "Foundry controls, pitch CV and fast repeated hits stay bounded at different rates" {
    inline for (models) |T| {
        for ([_]f64{ 8000, 44100, 96000, 384000 }) |rate| {
            var a = T{};
            a.prepare(rate);
            for (0..8) |i| {
                var p = T.Parameters{};
                const hi = i % 2 != 0;
                p.shape = @splat(if (hi) 1 else 0);
                p.pitch = @floatFromInt(if (hi) T.controls[0].max else T.controls[0].min);
                p.drive = 1;
                p.level = 1;
                p.decay = @as(f64, @floatFromInt(if (i < 4) T.controls[1].max else T.controls[1].min)) / 1000;
                a.setParameters(p);
                a.tune(if (i % 4 < 2) -6 else 6);
                a.trigger(1);
                for (0..384) |_| try expect(@abs(a.next()) <= 1);
            }
        }
    }
}

test "Foundry kick and tom settle on the labelled pitch and track an octave change" {
    inline for (.{ Kick, Tom }) |T| {
        var a = T{};
        a.prepare(48000);
        for ([_]f64{ 1, 2 }) |ratio| {
            a.tune(@log2(ratio));
            a.trigger(1);
            var first: usize = 0;
            var last: usize = 0;
            var crossings: usize = 0;
            var previous: f64 = 0;
            for (0..14400) |i| {
                const v = a.next();
                if (i > 4800 and previous < 0 and v >= 0) {
                    if (crossings == 0) first = i;
                    crossings += 1;
                    last = i;
                }
                previous = v;
            }
            try expect(crossings > 5);
            const hz = 48000 * @as(f64, @floatFromInt(crossings - 1)) / @as(f64, @floatFromInt(last - first));
            try std.testing.expectApproxEqRel(ratio * a.parameters.pitch, hz, 0.015);
        }
    }
}

test "Foundry clap preserves the last strike at maximum spacing and minimum room decay" {
    var a = Clap{};
    a.prepare(48000);
    var p = Clap.Parameters{};
    p.decay = 0.09;
    p.shape[0] = 1;
    p.shape[1] = 0;
    p.shape[5] = 0;
    a.setParameters(p);
    a.trigger(1);
    var before: f64 = 0;
    var after: f64 = 0;
    for (0..3864) |i| {
        const sample = a.next();
        if (i >= 3672) after += sample * sample else if (i >= 3480) before += sample * sample;
    }
    try expect(after > 0.1 and after > 5 * before);
}
