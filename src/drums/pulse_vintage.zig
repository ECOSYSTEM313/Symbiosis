//! Three one-pad machines. The compact trigger uses RC coupling and
//! asymmetric pulse recovery. The rhythm box multiplies two oscillator
//! pairs. The valve circuit switches tuned bridges and filtered noise
//! through an offset output stage and small open-back cabinet.
const std = @import("std");
const c = @import("pulse_common.zig");
const x = @import("strike.zig");
const math = @import("math.zig");
const Control = @import("control.zig");

pub const Series = enum { compact, box, valve };
const Compact = enum(i32) { kick, snare, low_tom, high_tom, closed, open, cymbal };
const Box = enum(i32) { kick, snare, rim, low_conga, high_conga, closed, open, cymbal, tamb, maraca, metal };
const Valve = enum(i32) { kick, tom, temple, wood, clave, triangle, maraca, brush, cymbal };
const Wiper = enum(i32) { single, flam, roll };
const Path = enum { bridge, wire, tom, hat, cymbal, tamb, maraca, brush, metal };
const Setup = struct {
    path: Path,
    hz: f64,
    life: f64,
    air: f64,
    noise: f64,
    stiffness: f64,
};

fn sound(path: Path, hz: f64, life: f64, air: f64, noise: f64, stiffness: f64) Setup {
    return .{ .path = path, .hz = hz, .life = life, .air = air, .noise = noise, .stiffness = stiffness };
}
// Durations below are time to -60 dB, not exponential time constants.
const compact = [_]Setup{
    sound(.bridge, 65, 0.30, 2800, 0.018, 0.03),
    sound(.wire, 190, 0.13, 1800, 0.82, 0.08),
    sound(.tom, 100, 0.40, 4500, 0.20, 0.2),
    sound(.tom, 165, 0.28, 4500, 0.15, 0.15),
    sound(.hat, 0, 0.087, 7100, 0.10, 0),
    sound(.hat, 0, 0.55, 7100, 0.095, 0),
    sound(.cymbal, 0, 1.74, 3500, 0.12, 0),
};
const box = [_]Setup{
    sound(.bridge, 58, 0.24, 2400, 0.01, 0.45),
    sound(.wire, 192, 0.11, 1850, 0.65, 0.18),
    sound(.bridge, 1620, 0.022, 4000, 0.12, 0),
    sound(.tom, 198, 0.16, 2900, 0.015, 0.12),
    sound(.tom, 335, 0.13, 4300, 0.012, 0.1),
    sound(.hat, 0, 0.20, 6800, 0.2, 0),
    sound(.hat, 0, 1.18, 6800, 0.2, 0),
    sound(.cymbal, 0, 2.6, 4900, 0.15, 0),
    sound(.tamb, 0, 0.46, 7800, 0.4, 0),
    sound(.maraca, 0, 0.125, 5400, 1, 0),
    sound(.metal, 0, 1.58, 4200, 0.09, 0),
};
const valve = [_]Setup{
    sound(.bridge, 58, 0.85, 1600, 0.012, 0.55),
    sound(.tom, 145, 0.65, 2400, 0.035, 0.3),
    sound(.bridge, 540, 0.30, 4600, 0.03, 0.05),
    sound(.bridge, 920, 0.22, 4800, 0.025, 0.02),
    sound(.bridge, 2450, 0.17, 5400, 0.015, 0),
    sound(.bridge, 3850, 1.8, 6800, 0.01, 0),
    sound(.maraca, 0, 0.18, 5200, 1, 0),
    sound(.brush, 0, 0.51, 2400, 1, 0),
    sound(.cymbal, 0, 2.35, 6400, 1, 0),
};

pub fn Instrument(comptime family: Series) type {
    return switch (family) {
        .compact => Compact,
        .box => Box,
        .valve => Valve,
    };
}

/// Use the same circuit for each standalone module and the whole-family tests.
/// A dedicated instrument has no sound selector to accidentally automate.
pub fn Machine(comptime family: Series, comptime fixed: ?Instrument(family)) type {
    const Sound = Instrument(family);
    const table = switch (family) {
        .compact => compact,
        .box => box,
        .valve => valve,
    };
    const names: []const []const u8 = switch (family) {
        .compact => &.{ "Kick", "Snare", "Low tom", "High tom", "Closed", "Open", "Cymbal" },
        .box => &.{ "Kick", "Snare", "Rim", "Low conga", "High conga", "Closed", "Open", "Cymbal", "Tamb", "Maraca", "Metal" },
        .valve => &.{ "Kick", "Tom", "Temple", "Wood", "Clave", "Triangle", "Maraca", "Brush", "Cymbal" },
    };
    return struct {
        const Self = @This();
        pub const Params = struct {
            sound: Sound = fixed orelse .kick,
            tune: f64 = 0,
            life: f64 = 1,
            color: f64 = 0.5,
            accent: f64 = 0.5,
            bite: f64 = 0.42,
            wiper: Wiper = .single,
            drive: f64 = 0.25,
            level: f64 = 0.8,
        };
        pub const knobs = (if (fixed == null) [_]Control{x.choice("sound", "SOUND", names)} else [_]Control{}) ++ [_]Control{
            c.tune_knob,                     c.life_knob,
            x.percent("color", "COLOR", 50), x.percent("accent", "ACCENT", 50),
            x.percent("bite", switch (family) {
                .compact => "SNAP",
                .box => "SHIMMER",
                .valve => "CONTACT",
            }, 42),
        } ++ if (family == .valve) [_]Control{x.choice("wiper", "WIPER", &.{ "Single", "Flam", "Roll" })} else [_]Control{};
        setup: Setup = table[0],
        rate: f64 = 48000,
        pitch: f64 = 1,
        pole: c.Mode = .{},
        second: c.Mode = .{},
        body: c.Env = .{},
        high: c.Env = .{},
        bend: c.Env = .{},
        edge: c.Env = .{},
        seed: c.Dust = .{},
        hp: x.Pole = .{},
        lp: x.Pole = .{},
        dc: x.Pole = .{},
        cab: x.Pole = .{},
        hp_a: f64 = 0,
        lp_a: f64 = 0,
        dc_a: f64 = 0,
        cab_a: f64 = 0,
        bands: [2]x.Poles = @splat(.{}),
        coeff: [2]x.Poles.Set = undefined,
        phases: [6]f64 = .{ 0.03, 0.33, 0.74, 0.16, 0.88, 0.23 },
        steps: [6]f64 = undefined,
        shimmer: f64 = 0,
        voltage: f64 = 0,
        contacts: u8 = 0,
        until: usize = 0,
        spacing: usize = 0,
        pulse: usize = 0,
        cap: x.Pole = .{},
        amount: f64 = 0,
        hold: f64 = 0,

        pub fn configure(s: *Self, p: *const Params, rate: f64, tuned: f64) void {
            s.setup = table[@intCast(@backingInt(fixed orelse p.sound))];
            const row = s.setup;
            s.rate = rate;
            s.pitch = tuned * @exp2(p.tune);
            const life = row.life * p.life;
            s.pole.set(row.hz * s.pitch, life, rate);
            s.second.set(row.hz * s.pitch * (if (family == .valve) @as(f64, 1.48) else 2.01), life * 0.43, rate);
            s.body.set(life, rate);
            s.high.set(switch (row.path) {
                .wire => p.life * (if (family == .compact) @as(f64, 0.3246) else 0.49),
                .bridge, .tom => 0.31 * life,
                else => 0.39 * life,
            }, rate);
            s.edge.set(0.0055, rate);
            s.bend.set(@min(0.17, life * 0.52), rate);
            const tone = @exp2(2 * (p.color - 0.5));
            const band = @min(0.385 * rate, row.air * tone * @sqrt(s.pitch));
            s.hp_a = x.Pole.amount(@min(rate * 0.28, if (row.hz > 0) row.air * tone else 4900 * tone), rate);
            s.lp_a = x.Pole.amount(if (row.path == .wire) 12000 * tone else row.air * tone, rate);
            s.coeff[0] = x.Poles.Set.at(band, if (row.path == .tamb) 0.45 else 0.69, rate);
            s.coeff[1] = x.Poles.Set.at(@min(0.41 * rate, 7100 * tone), 0.77, rate);
            s.dc_a = x.Pole.amount(if (family == .valve) 85 else 18, rate);
            s.cab_a = x.Pole.amount(6500 * tone, rate);
            // The trigger capacitor sees 10 k and either 22 or 47 nF.
            const tau: f64 = if (row.path == .wire) 0.00022 else 0.00047;
            s.amount = 1 - math.exp(-1 / (tau * rate));
            for (&s.steps, [_]f64{ 210, 275, 340, 420, 540, 680 }, 0..) |*step, hz, i| {
                const f = if (family == .compact) hz else ([_]f64{ 312, 468.5, 718, 1085, 0, 0 })[i];
                step.* = @min(0.37, f * s.pitch / rate);
            }
            s.spacing = @intFromFloat(@round((if (p.wiper == .flam) @as(f64, 0.025) else 0.051) * rate));
        }
        pub fn hit(s: *Self, p: *const Params, v: f64) void {
            // A softer strike lowers both VCA gain and the charge at the input.
            s.voltage = (5 + 9 * (1 - p.accent * (1 - v))) / 14;
            s.contacts = if (family == .valve) switch (p.wiper) {
                .single => 1,
                .flam => 2,
                .roll => 4,
            } else 1;
            s.until = 0;
            s.pole.a = 0;
            s.pole.b = 0;
            s.second.a = 0;
            s.second.b = 0;
            s.cap = .{};
            s.bands = @splat(.{});
            s.hp = .{};
            s.lp = .{};
            s.dc = .{};
            s.cab = .{};
        }
        fn pulseAt(s: *Self, p: *const Params) f64 {
            var input: f64 = 0;
            if (s.contacts > 0 and s.until == 0) {
                s.contacts -= 1;
                s.until = s.spacing;
                s.pulse = @intFromFloat(@max(1, @round(s.rate * 0.001)));
                s.hold = s.voltage;
                s.body.value = s.hold;
                s.high.value = s.hold * s.hold;
                s.bend.value = s.hold;
                s.edge.value = s.hold;
                input = s.hold;
                s.voltage *= 0.88;
            }
            if (s.until > 0) s.until -= 1;
            if (family != .compact) return input;
            const charge = s.cap.high(if (s.pulse > 0) s.hold else 0, s.amount);
            if (s.pulse > 0) s.pulse -= 1;
            // Normalise integrated charge over a one millisecond positive
            // pulse. The recovery edge passes only a fraction through the diode.
            return s.amount * (if (charge < 0) charge * 0.15 else charge) * (1.12 + 0.35 * p.bite);
        }
        fn metal(s: *Self, p: *const Params, w: f64, env: f64, bright: f64) f64 {
            const row = s.setup;
            if (family == .valve or row.path == .maraca) {
                const tap = s.bands[0].next(w, &s.coeff[0]);
                const y = if (family == .box) tap[2] + p.bite * tap[1] else if (row.path == .cymbal) tap[2] else tap[1];
                const rise = if (row.path == .brush) 1 - 0.98 * s.bend.value else 1;
                return 3 * y * env * rise;
            }
            const sq = c.bank(6, &s.phases, s.steps);
            var metal_wave: f64 = 0;
            if (family == .compact) {
                for (sq) |q| metal_wave += q / 3;
            } else metal_wave = (sq[0] * sq[1] + sq[2] * sq[3]) * 0.5;
            const exc = std.math.lerp(metal_wave, w, row.noise);
            const band = s.bands[0].next(exc, &s.coeff[0]);
            if (family == .compact) {
                const upper = s.bands[1].next(exc, &s.coeff[1])[1];
                return 5.2 * s.hp.high(0.75 * env * band[1] + (0.65 + p.bite) * bright * upper, s.hp_a);
            }
            const wobble = x.sine(x.turn(&s.shimmer, 1.8 / s.rate));
            const focus = x.Poles.Set.at((4200 + 1400 * wobble) * @exp2(2 * (p.color - 0.5)), 0.33, s.rate);
            const scan = s.bands[1].next(exc, &focus)[1];
            const y = switch (row.path) {
                .tamb => band[1],
                .metal => scan,
                else => band[2],
            };
            return 3.5 * (y * env + p.bite * scan * bright);
        }
        pub fn tick(s: *Self, p: *const Params) f64 {
            const row = s.setup;
            const poke = s.pulseAt(p);
            const w = s.seed.white();
            const env = s.body.next();
            const bright = s.high.next();
            const bend = s.bend.next();
            const edge = s.edge.next();
            var y: f64 = 0;
            if (row.hz > 0) {
                const stiff = if (family == .compact and row.path == .tom) @min(1, s.pole.b * s.pole.b) else bend;
                y = s.pole.next(poke, 1 + row.stiffness * stiff);
                const shell = s.second.next(poke, 1 + row.stiffness * 0.3 * bend);
                y += shell * (if (family == .box) 0.23 * p.bite else 0.08);
                if (row.path == .wire) y = 0.74 * y + 2.1 * row.noise * bright * s.hp.high(w, s.hp_a) else y += row.noise * w * bright;
                if (family == .compact) y += p.bite * edge * w * 0.32;
                y = s.lp.low(y, s.lp_a);
            } else y = s.metal(p, w, env, bright);
            if (family == .valve) {
                const signal = y + 0.42 * edge * w * p.bite;
                const triode = x.saturate(signal * 1.7 + 0.12) - x.saturate(0.12);
                return s.cab.low(s.dc.high(triode, s.dc_a), s.cab_a);
            }
            return s.dc.high(y, s.dc_a);
        }
        pub fn active(s: *const Self) bool {
            return s.contacts > 0 or s.body.active() or s.high.active() or @abs(s.dc.at) > x.silence or @abs(s.cab.at) > x.silence;
        }
    };
}
