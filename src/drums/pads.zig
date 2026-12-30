//! Five electronic drums with a pad each: a tone that falls, a noise, a filter, and one
//! peculiar thing that the rest hangs on.
//!
//! Hailstone has a click, a noise and a triangle in front of one filter of four poles
//! that falls with them. Starfall sweeps either way and has a slow oscillator that goes
//! on until it is a tone itself. Taiga goes through two amplifiers that are too slow for
//! what they get and howl. Gale has wind in its pitch, so its tone and its noise are one
//! thing. Cinder is a tube that hardly gets any voltage, and less of it the louder it is.
const std = @import("std");
const analog = @import("analog");
const Control = @import("control.zig");
const math = @import("math.zig");
const noise = @import("tones.zig").noise;
const x = @import("strike.zig");
const wide = analog.wide;

const Voice = enum { hail, star, taiga, gale, cinder };
pub const Hailstone = Pad(.hail);
pub const Starfall = Pad(.star);
pub const Taiga = Pad(.taiga);
pub const Gale = Pad(.gale);
pub const Cinder = Pad(.cinder);

fn Pad(comptime voice: Voice) type {
    return struct {
        const Self = @This();
        pub const Wave = enum(i32) { triangle, sine, saw, square };
        pub const Parameters = struct {
            wave: Wave = .triangle,
            pitch: f64 = switch (voice) {
                .hail => 110,
                .star => 220,
                .taiga => 72,
                .gale => 130,
                .cinder => 58,
            },
            sweep: f64 = switch (voice) {
                .hail => 1.1,
                .star => 2,
                .taiga => 1.5,
                .gale => 1,
                .cinder => 1.4,
            },
            fall: f64 = switch (voice) {
                .hail => 0.24,
                .star => 0.5,
                .taiga => 0.09,
                .gale => 0.2,
                .cinder => 0.07,
            },
            decay: f64 = switch (voice) {
                .hail => 0.45,
                .star => 0.7,
                .taiga => 0.5,
                .gale => 0.6,
                .cinder => 0.55,
            },
            mix: f64 = switch (voice) {
                .hail => 0.25,
                .star => 0,
                .taiga => 0.12,
                .gale => 0.3,
                .cinder => 0.08,
            },
            click: f64 = 0.4,
            cutoff: f64 = if (voice == .taiga) 700 else if (voice == .hail) 1400 else 3500,
            reso: f64 = if (voice == .taiga) 0.75 else 0.25,
            open: f64 = if (voice == .taiga) 1.5 else 2,
            hz: f64 = 6,
            depth: f64 = 0,
            ring: f64 = 0,
            wind: f64 = 0.45,
            grain: f64 = 900,
            starve: f64 = 0.45,
            sag: f64 = 0.5,
            back: f64 = 0.22,
            chaos: f64 = 0.15,
            level: f64 = 0.8,
        };
        const first = Parameters{};
        fn as(v: f64, per: f64) i32 {
            return @intFromFloat(@round(v * per));
        }
        const pitch = x.pitch(25, 1200, as(first.pitch, 1));
        const sweep = x.octaves("sweep", "SWEEP", if (voice == .taiga or voice == .cinder) 0 else -300, 400, as(first.sweep, 100));
        const fall = x.time("fall", "FALL MS", 5, 3000, as(first.fall, 1000));
        const decay = x.time("decay", "DECAY MS", 20, 5000, as(first.decay, 1000));
        const mix = x.percent("mix", "NOISE", as(first.mix, 100));
        const cutoff = Control{ .field = "cutoff", .name = "CUTOFF", .min = 40, .max = 14000, .initial = as(first.cutoff, 1), .per = 1, .log = true };
        const waves = x.choice("wave", "WAVE", &.{ "Triangle", "Sine", "Saw", "Square" });
        pub const controls = switch (voice) {
            .hail => [_]Control{ pitch, sweep, fall, decay, mix, x.percent("click", "CLICK", 40), cutoff, x.percent("reso", "RESO", 25), x.octaves("open", "F SWEEP", -400, 600, 200), x.level },
            .star => [_]Control{ waves, pitch, sweep, fall, decay, mix, .{ .field = "hz", .name = "LFO HZ", .min = 10, .max = 200000, .initial = 600, .per = 100, .digits = 2, .log = true }, x.percent("depth", "LFO AMT", 0), x.percent("ring", "RING", 0), cutoff, x.percent("reso", "RESO", 25), x.level },
            .taiga => [_]Control{ pitch, sweep, fall, decay, mix, cutoff, x.percent("reso", "HOWL", 75), x.octaves("open", "F SWEEP", -400, 600, 150), x.level },
            .gale => [_]Control{ pitch, sweep, fall, decay, x.percent("wind", "WIND", 45), .{ .field = "grain", .name = "WIND HZ", .min = 5, .max = 12000, .initial = 900, .per = 1, .log = true }, mix, x.level },
            .cinder => [_]Control{ pitch, sweep, fall, decay, x.percent("starve", "STARVE", 45), x.percent("sag", "SAG", 50), x.time("back", "BACK MS", 10, 2000, 220), x.percent("chaos", "CHAOS", 15), mix, x.level },
        };

        parameters: Parameters = .{},
        rate: f64 = 48000,
        tuned: f64 = 1,
        tail: x.Tail = .{},
        phase: f64 = 0,
        slow: f64 = 0,
        env: f64 = 0,
        env_keep: f64 = 0,
        drop: f64 = 0,
        drop_keep: f64 = 0,
        tick: f64 = 0,
        tick_keep: f64 = 0,
        velocity: f64 = 0,
        seed: u32 = 0x4e21,
        four: x.Four = .{},
        two: x.Poles = .{},
        air: [2]x.Pole = @splat(.{}),
        steady: x.Pole = .{},
        halve: x.Halve = .{},
        bare: if (voice == .taiga) analog.strays.Bare else void = if (voice == .taiga) .{} else {},
        /// How much of its voltage the tube has, and what this one hit is like.
        rail: f64 = 1,
        mood: [2]f64 = @splat(0),

        pub fn prepare(s: *Self, rate: f64) void {
            s.rate = x.safeRate(rate);
            s.reset();
        }
        pub fn reset(s: *Self) void {
            s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
            s.tail.prepare(s.rate);
            s.shape();
        }
        pub fn setParameters(s: *Self, p: Parameters) void {
            if (std.meta.eql(p, s.parameters)) return;
            s.parameters = p;
            s.shape();
        }
        fn shape(s: *Self) void {
            s.env_keep = x.keep(s.parameters.decay, s.rate);
            s.drop_keep = x.keep(s.parameters.fall, s.rate);
            s.tick_keep = x.keep(0.006, s.rate);
        }
        /// Octaves away from the knob.
        pub fn tune(s: *Self, by: f64) void {
            s.tuned = @exp2(std.math.clamp(by, -6, 6));
        }
        pub fn trigger(s: *Self, velocity: f64) void {
            const v = math.clamp01(velocity);
            if (v == 0) return;
            s.tail.hit();
            s.velocity = v;
            s.env = 1;
            s.drop = 1;
            s.tick = 1;
            s.phase = 0;
            s.slow = 0;
            // What they still hold is in the tail.
            s.four = .{};
            s.two = .{};
            s.steady = .{};
            s.halve = .{};
            if (voice == .taiga) s.bare = .{};
            if (voice == .cinder) for (&s.mood) |*m| {
                m.* = noise(&s.seed);
            };
        }
        pub fn isActive(s: *const Self) bool {
            return s.env >= x.silence;
        }
        fn waveAt(s: *Self, by: f64) f64 {
            const t = x.turn(&s.phase, by);
            const size = @abs(by);
            return switch (s.parameters.wave) {
                .triangle => x.triangle(t),
                .sine => x.sine(t),
                .saw => 0.75 * x.saw(t, size),
                .square => 0.7 * x.square(t, size),
            };
        }
        pub fn next(s: *Self) f64 {
            if (!s.isActive()) return 0;
            const p = &s.parameters;
            const white = noise(&s.seed);
            const hard = 0.55 + 0.45 * s.velocity;
            var octaves = p.sweep * s.drop * hard;
            var y: f64 = 0;
            switch (voice) {
                .hail => {
                    const t = x.triangle(x.turn(&s.phase, s.step(octaves)));
                    y = (1 - p.mix) * t + 1.1 * p.mix * white + 1.6 * p.click * s.tick * (0.5 + 0.5 * white);
                    y = 1.35 * s.four.next(y, p.cutoff * @exp2(p.open * s.drop * hard), 3.8 * p.reso, s.rate) * (1 + 1.4 * p.reso);
                },
                .star => {
                    const turned = x.sine(x.turn(&s.slow, @min(0.45, p.hz / s.rate)));
                    octaves += 2 * p.depth * turned;
                    y = s.waveAt(s.step(octaves));
                    y *= 1 - p.ring + p.ring * turned;
                    y = (1 - p.mix) * y + p.mix * white;
                    const set = x.Poles.Set.at(@min(p.cutoff * s.tuned, 0.42 * s.rate), 2 * (1 - 0.94 * p.reso), s.rate);
                    y = 1.2 * s.two.next(y, &set)[0];
                },
                .gale => {
                    // The wind is made slower by one filter and as strong again by its
                    // gain, whatever its pace.
                    const a = x.Pole.amount(p.grain, s.rate);
                    const blown = s.air[0].low(white, a) * @min(12, 0.75 / @sqrt(a));
                    // In frequency and not in octaves, so it may stop the wave and turn
                    // it back, and the middle stays where the knob says.
                    const own = s.step(octaves);
                    const step_ = std.math.clamp(own * (1 + 14 * p.wind * p.wind * blown), -0.42, 0.42);
                    y = x.sine(x.turn(&s.phase, step_));
                    const hiss = s.air[1].high(white, x.Pole.amount(p.pitch * s.tuned * 4, s.rate));
                    y = (1 - p.mix) * y + p.mix * hiss * (0.3 + 0.7 * s.drop);
                },
                .taiga => {
                    const step_ = s.step(octaves);
                    const saw = x.saw(x.turn(&s.phase, step_), step_);
                    const in = ((1 - p.mix) * saw + p.mix * white) * s.env;
                    const hz = @min(p.cutoff * @exp2(p.open * s.drop * hard), 0.2 * 2 * s.rate);
                    const rate2: f32 = @floatCast(2 * s.rate);
                    const g = wide.tune(@splat(@floatCast(hz)), rate2);
                    const c = analog.vcf.Control{ .k = @splat(@floatCast(p.reso)), .mode = 0, .rate = rate2 };
                    var pair: [2]f64 = undefined;
                    for (&pair) |*o| o.* = s.bare.tick(@splat(@floatCast(in)), g, &c)[0];
                    y = 1.1 * s.halve.next(pair[0], pair[1]);
                },
                .cinder => {
                    // What the tube still has decides about its pitch, about where it
                    // stands on its curve, and about how loud it can be.
                    const have = s.rail * (1 - 0.75 * p.starve);
                    octaves += p.chaos * 0.35 * s.mood[0] - 1.1 * p.sag * (1 - s.rail);
                    const t = x.sine(x.turn(&s.phase, s.step(octaves)));
                    const drive = s.env * ((1 - 0.6 * p.mix) * t + p.mix * white);
                    const lean = p.starve * (0.55 + 0.35 * p.chaos * s.mood[1]) + 0.6 * p.sag * (1 - s.rail);
                    const room = 0.12 + 0.88 * have;
                    y = (plate(1.9 * drive - lean, have, room) - plate(-lean, have, room)) / @sqrt(room);
                    // It takes more when it is loud, and gets it back slowly.
                    const taken = 34 * p.sag * @abs(drive) * s.rail;
                    s.rail += ((1 - s.rail) / @max(0.005, p.back) - taken) / s.rate;
                    s.rail = std.math.clamp(s.rail, 0.05, 1);
                    y = 1.5 * s.steady.high(y, x.Pole.amount(18, s.rate));
                },
            }
            // The howl of Taiga has to end with the hit, so it is closed behind it too.
            const gain = p.level * s.velocity * s.env;
            s.env *= s.env_keep;
            s.drop = x.fall(s.drop, s.drop_keep);
            s.tick = x.fall(s.tick, s.tick_keep);
            return s.tail.next(gain * x.saturate(1.5 * y));
        }
        /// The grid stops the current on one side, the empty rail on the other.
        fn plate(grid: f64, have: f64, room: f64) f64 {
            return if (grid < 0) -room * x.saturate(-grid / (0.35 + 0.4 * have)) else room * 0.8 * x.saturate(1.6 * grid / room);
        }
        fn step(s: *const Self, octaves: f64) f64 {
            return std.math.clamp(s.parameters.pitch * s.tuned * @exp2(octaves), 1, 0.4 * s.rate) / s.rate;
        }
    };
}
