//! Small single-purpose instruments. Dust uses short analog-style envelopes.
//! Pulsar separates a pitched tail from a velocity-sensitive FM attack.
//! Drumskin exposes three tunings of Bullfrog's coupled skin, shell and wires.
const std = @import("std");
const Control = @import("control.zig");
const share = Control.share;
const math = @import("math.zig");
const noise = @import("tones.zig").noise;
const Bullfrog = @import("bullfrog.zig");

fn pitch(low: i32, high: i32, initial: i32) Control {
    return .{ .field = "pitch", .name = "PITCH HZ", .min = low, .max = high, .initial = initial, .per = 1, .log = true };
}
fn decay(ms: i32, longest: i32) Control {
    return .{ .field = "decay", .name = "DECAY MS", .min = 20, .max = longest, .initial = ms, .per = 1000, .log = true };
}
const level = share("level", "LEVEL", 80);

const Voice = enum { kick, snare, hat, fm_kick, fm_snare };
pub const DustKick = Electronic(.kick);
pub const DustSnare = Electronic(.snare);
pub const DustHat = Electronic(.hat);
pub const PulsarKick = Electronic(.fm_kick);
pub const PulsarSnare = Electronic(.fm_snare);

/// Decay controls give the time to -60 dB.
fn keep(seconds: f64, rate: f64) f64 {
    return @exp(-6.907755279 / (seconds * rate));
}
fn safeRate(hz: f64) f64 {
    return if (hz >= 1000 and hz <= 768000) hz else 48000;
}
fn advance(phase: *f64, step: f64) f64 {
    phase.* += step;
    phase.* -= @floor(phase.*);
    return math.sin(phase.* * std.math.tau);
}
fn saturate(x: f64) f64 {
    return x / @sqrt(1 + x * x);
}
/// Round the rising and falling edges of a square wave over two samples
/// with a polynomial step correction to suppress aliased metal overtones.
fn edgeCorrection(t: f64, step: f64) f64 {
    const d = if (t < step) t else if (t > 1 - step) t - 1 else return 0;
    const k = 1 - @abs(d) / step;
    return if (d >= 0) -k * k else k * k;
}
fn pulse(phase: *f64, step: f64) f64 {
    phase.* += step;
    if (phase.* >= 1) phase.* -= 1;
    const t = phase.*;
    const square: f64 = if (t < 0.5) 1 else -1;
    return square + edgeCorrection(t, step) - edgeCorrection(if (t < 0.5) t + 0.5 else t - 0.5, step);
}

fn Electronic(comptime voice: Voice) type {
    const fm = voice == .fm_kick or voice == .fm_snare;
    const snare = voice == .snare or voice == .fm_snare;
    const hat = voice == .hat;
    const length = switch (voice) {
        .kick => 730,
        .snare => 260,
        .hat => 105,
        .fm_kick => 980,
        .fm_snare => 370,
    };
    return struct {
        const Self = @This();
        pub const Parameters = struct {
            pitch: f64 = if (hat) 385 else if (snare) 184 else 53,
            decay: f64 = @as(f64, length) / 1000,
            sweep: f64 = if (snare) 0.28 else 0.58,
            color: f64 = 0.5,
            click: f64 = 0.32,
            wires: f64 = 0.59,
            note: i32 = if (snare) 6 else 9,
            octave: i32 = if (snare) 3 else 1,
            fine: i32 = 0,
            ratio: f64 = if (snare) 3.17 else 2,
            amount: f64 = if (snare) 0.65 else 0.44,
            contour: f64 = if (snare) 0.145 else 0.077,
            level: f64 = 0.8,
        };
        pub const controls = switch (voice) {
            .kick => [_]Control{ pitch(28, 155, 53), decay(length, 3400), share("sweep", "BEND", 58), share("click", "BEATER", 32), level },
            .snare => [_]Control{ pitch(95, 430, 184), decay(length, 1400), share("wires", "SNAP", 59), share("color", "TONE", 50), level },
            .hat => [_]Control{ pitch(220, 820, 385), decay(length, 1900), share("color", "METAL", 50), level },
            .fm_kick, .fm_snare => [_]Control{
                .{ .field = "note", .name = "ROOT", .max = 11, .initial = if (snare) 6 else 9, .labels = &.{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" } },
                .{ .field = "octave", .name = "OCTAVE", .min = 0, .max = 5, .initial = if (snare) 3 else 1 },
                .{ .field = "fine", .name = "CENTS", .min = -100, .max = 100, .initial = 0 },
                decay(length, 5000),
                .{ .field = "ratio", .name = "RATIO", .min = 25, .max = 1200, .initial = if (snare) 317 else 200, .digits = 2 },
                share("amount", "FM", if (snare) 65 else 44),
                .{ .field = "contour", .name = "FM MS", .min = 4, .max = 1800, .initial = if (snare) 145 else 77, .per = 1000, .log = true },
                share("sweep", "BEND", if (snare) 28 else 58),
                if (snare) share("wires", "WIRES", 59) else share("click", "BEATER", 32),
                level,
            },
        };

        parameters: Parameters = .{},
        rate: f64 = 48000,
        hz: f64 = 0,
        tuned: f64 = 1,
        decay_keep: f64 = 0,
        bend_keep: f64 = 0,
        click_keep: f64 = 0,
        fm_keep: f64 = 0,
        fade_keep: f64 = 0,
        filter: f64 = 0,
        seed: u32 = 0x6f10d9,
        phases: [6]f64 = @splat(0),
        velocity: f64 = 0,
        env: f64 = 0,
        bend: f64 = 0,
        edge: f64 = 0,
        index: f64 = 0,
        low: f64 = 0,
        previous: f64 = 0,
        fade: f64 = 0,
        old: f64 = 0,
        last: f64 = 0,

        pub fn prepare(s: *Self, rate: f64) void {
            s.rate = safeRate(rate);
            s.reset();
        }
        pub fn reset(s: *Self) void {
            s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
            s.shape();
        }
        pub fn setParameters(s: *Self, p: Parameters) void {
            if (std.meta.eql(s.parameters, p)) return;
            s.parameters = p;
            s.shape();
        }
        /// Octaves away from the knob.
        pub fn tune(s: *Self, by: f64) void {
            const to = @exp2(std.math.clamp(by, -6, 6));
            if (to == s.tuned) return;
            s.tuned = to;
            s.shape();
        }
        fn shape(s: *Self) void {
            const p = s.parameters;
            const hz = if (fm) 440 * @exp2(math.fl(100 * (12 * p.octave + p.note - 57) + p.fine) / 1200) else p.pitch;
            s.hz = @min(0.38 * s.rate, hz * s.tuned);
            s.decay_keep = keep(p.decay, s.rate);
            s.bend_keep = keep(if (snare) 0.046 else 0.079, s.rate);
            s.click_keep = keep(0.012, s.rate);
            s.fm_keep = keep(p.contour, s.rate);
            s.fade_keep = keep(0.0025, s.rate);
            const cutoff = if (hat) 7200 else if (snare) 650 + 4100 * p.color else 2400;
            s.filter = 1 - @exp(-std.math.tau * @min(0.33, cutoff / s.rate));
        }
        pub fn trigger(s: *Self, velocity: f64) void {
            const v = math.clamp01(velocity);
            if (v == 0) return;
            // Keep a short tail across rolls so a phase reset cannot cut a peak.
            s.old = s.last;
            s.fade = if (s.isActive()) 1 else 0;
            s.velocity = v;
            s.env = 1;
            s.edge = 1;
            s.bend = 0.42 + v * 0.58;
            s.index = 0.28 + v * 0.72;
            s.previous = 0;
            if (!hat) s.phases = @splat(0);
        }
        fn metallic(s: *Self, white: f64) f64 {
            // Inharmonic oscillators keep their phase from one stroke to the next.
            var metal: f64 = 0;
            for (&s.phases, [_]f64{ 1, 1.49, 1.88, 2.71, 3.98, 5.26 }) |*phase, ratio| {
                const step = s.hz * ratio / s.rate;
                if (step >= 0.39) continue;
                metal += pulse(phase, step);
            }
            const mix = s.parameters.color;
            const raw = white * (1 - 0.8 * mix) + metal * (0.09 + 0.35 * mix);
            s.low += s.filter * (raw - s.low);
            return 3 * (raw - s.low) * (1 + 0.65 * s.edge);
        }
        fn tone(s: *Self, white: f64) f64 {
            const p = s.parameters;
            const bent = @min(0.40 * s.rate, s.hz * (1 + p.sweep * s.bend * (if (snare) @as(f64, 1.55) else 6.4)));
            var body: f64 = 0;
            if (fm) {
                // Two samples per frame and a three-tap low pass. Limit deviation
                // as the upper sideband approaches the output Nyquist frequency.
                const mod = @min(bent * p.ratio, 0.36 * s.rate);
                const depth = @min(mod * 8 * p.amount * p.amount * s.index, @max(0, 0.46 * s.rate - mod - bent));
                for (0..2) |k| {
                    const f = bent + depth * advance(&s.phases[1], mod / (2 * s.rate));
                    const x = advance(&s.phases[0], f / (2 * s.rate));
                    body += if (k == 0) 0.25 * s.previous + 0.5 * x else 0.25 * x;
                    s.previous = x;
                }
            } else {
                body = advance(&s.phases[0], bent / s.rate);
            }
            s.low += s.filter * (white - s.low);
            const hiss = white - s.low;
            if (snare) {
                const rim = advance(&s.phases[2], @min(0.4, 1.59 * bent / s.rate));
                const shell = body + 0.48 * rim * s.env;
                return (1 - 0.75 * p.wires) * shell + 1.9 * p.wires * hiss * (0.5 + 0.5 * s.velocity);
            }
            return body + p.click * s.edge * (hiss + 0.7 * body);
        }
        pub fn next(s: *Self) f64 {
            if (!s.isActive()) return 0;
            const white = noise(&s.seed);
            const signal = if (hat) s.metallic(white) else s.tone(white);
            const gain = s.parameters.level * s.velocity * s.env;
            const fresh = gain * saturate(signal * (1.25 + 0.55 * s.velocity));
            s.fade = fall(s.fade, s.fade_keep);
            s.last = fresh + s.fade * (s.old - fresh);
            s.env *= s.decay_keep;
            s.edge = fall(s.edge, s.click_keep);
            s.bend = fall(s.bend, s.bend_keep);
            s.index = fall(s.index, s.fm_keep);
            if (s.env < 0.00001) s.last = 0;
            return s.last;
        }
        fn fall(x: f64, coefficient: f64) f64 {
            return if (x < 1e-9) 0 else x * coefficient;
        }
        pub fn isActive(s: *const Self) bool {
            return s.env >= 0.00001;
        }
    };
}

pub const Drumskin = struct {
    pub const Shell = enum(i32) { tom, snare, bass };
    pub const Parameters = struct {
        shell: Shell = .tom,
        pitch: f64 = 145,
        decay: f64 = 0.49,
        stick: f64 = 0.6,
        position: f64 = 0.35,
        level: f64 = 0.8,
    };
    pub const controls = [_]Control{
        .{ .field = "shell", .name = "SHELL", .max = 2, .initial = 0, .labels = &.{ "Tom", "Snare", "Bass drum" } },
        pitch(36, 390, 145),
        decay(490, 3800),
        share("stick", "STICK", 60),
        share("position", "POSITION", 35),
        level,
    };
    parameters: Parameters = .{},
    skin: Bullfrog = .{},

    pub fn prepare(s: *Drumskin, rate: f64) void {
        s.skin.prepare(safeRate(rate));
        s.shape();
    }
    pub fn setParameters(s: *Drumskin, p: Parameters) void {
        if (std.meta.eql(p, s.parameters)) return;
        s.parameters = p;
        s.shape();
    }
    fn shape(s: *Drumskin) void {
        const p = s.parameters;
        const snare = p.shell == .snare;
        const bass = p.shell == .bass;
        s.skin.setParameters(.{
            .pitch = if (bass) p.pitch * 0.5 else p.pitch,
            .hard = if (bass) 0.14 + p.stick * 0.66 else 0.26 + p.stick * 0.74,
            .weight = if (bass) 0.94 else 0.48,
            .place = p.position,
            .ring = p.decay,
            .damp = if (snare) 0.77 else if (bass) 0.65 else 0.44,
            .bend = if (snare) 0.19 else 0.42,
            .shell = 0.44,
            .wires = if (snare) 0.92 else 0,
            .tight = 0.28 + 0.57 * p.stick,
            .spread = 0.48,
        });
    }
    pub fn trigger(s: *Drumskin, velocity: f64) void {
        s.skin.trigger(velocity);
    }
    pub fn next(s: *Drumskin) [2]f64 {
        var pair = s.skin.next();
        for (&pair) |*x| x.* = s.parameters.level * saturate(0.65 * x.*);
        return pair;
    }
    pub fn isActive(s: *const Drumskin) bool {
        return s.skin.isActive();
    }
    pub fn reset(s: *Drumskin) void {
        s.skin.reset();
    }
};
