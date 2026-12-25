//! What stands around the oscillators and the filters in Sequential's
//! synthesizers, as modules: the envelope, the amplifier that also gives a voice
//! its place, Poly-Mod, the mixer with a stick and what moves the stick, and a
//! whole voice on one chip. Each works on all voices at once.
const std = @import("std");
const analog = @import("analog");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Vintage = @import("vintage.zig");
const w = analog.wide;
const core = analog.prophet;
const small = analog.small;
const vcf = analog.vcf;
const V = w.V;
const all = w.all;
const first = Vintage.first;
const lanes = Vintage.lanes;
const give = Vintage.give;
const unit = Vintage.unit;
const finite = Vintage.finite;
const gains = Vintage.gains;
const audio = Vintage.audio;
const cv = Vintage.cv;
const knob = Vintage.knob;
const range = Vintage.range;
const curved = Vintage.curved;
const choice = Vintage.choice;
const Port = Module.Port;
const Param = Module.Param;
const Inputs = Module.Inputs;

/// Settings that move evenly through each block, so that turning them makes no
/// steps.
pub fn Ramps(comptime n: usize) type {
    return struct {
        at: [n]f32 = @splat(0),
        by: [n]f32 = @splat(0),
        end: [n]f32 = @splat(std.math.nan(f32)),
        const Self = @This();
        pub fn begin(r: *Self, goals: [n]f32, frames: usize) void {
            for (&r.at, &r.by, &r.end, goals) |*at, *by, *end, goal| {
                at.* = if (std.math.isNan(end.*)) goal else end.*;
                by.* = (goal - at.*) / @as(f32, @floatFromInt(frames));
                end.* = goal;
            }
        }
        fn one(r: *const Self, k: usize, i: usize) f32 {
            return r.at[k] + r.by[k] * @as(f32, @floatFromInt(i + 1));
        }
        pub fn get(r: *const Self, k: usize, i: usize) V {
            return all(r.one(k, i));
        }
    };
}
/// Where the stick of each voice was a moment ago, for its picture. The audio
/// thread writes this, and the window reads it.
pub const Seen = struct {
    at: [sig.voices]std.atomic.Value(u32) = @splat(.init(nowhere)),
    const nowhere: u32 = 0x8000_8000;
    const Both = [2]i16;
    fn show(s: *Seen, voice: usize, x: f32, y: f32) void {
        const spot = Both{ @intFromFloat(std.math.clamp(x, -1, 1) * 32767), @intFromFloat(std.math.clamp(y, -1, 1) * 32767) };
        s.at[voice].store(@bitCast(spot), .monotonic);
    }
    /// The voices from this one on are nowhere.
    pub fn clear(s: *Seen, from: usize) void {
        for (s.at[from..]) |*x| x.store(nowhere, .monotonic);
    }
    pub fn get(s: *const Seen, voice: usize) ?[2]f32 {
        const v = s.at[voice].load(.monotonic);
        if (v == nowhere) return null;
        const spot: Both = @bitCast(v);
        return .{ @as(f32, @floatFromInt(spot[0])) / 32767, @as(f32, @floatFromInt(spot[1])) / 32767 };
    }
};
/// What a voltage at the jack for the time does, in halvings of it. With the knob
/// at 100, one makes everything sixteen times as long.
pub fn hurry(jack: V, amount: f32) V {
    return jack * all(-0.04 * amount);
}

pub const Adsr = struct {
    circuit: core.Adsr = .{},
    setup: core.Adsr.Setup = undefined,
    /// How fast the attack, the decay and the release of each voice are, from -1
    /// to 1.
    own: [3]V,
    pub const about = Module.Descriptor{
        .name = "CEM3310 envelope",
        .what = "ADSR, later Prophet-5",
        .words = "sequential curtis ssm2056 ssm2050 oberheim",
        .in = &.{ cv("Gate"), cv("Trigger"), cv("Velo"), cv("Time"), cv("Pitch") },
        .out = &.{ cv("Env"), cv("Inverse") },
        .params = &.{ curved("ATTACK", 1, 20000, 3), curved("DECAY", 1, 20000, 500), knob("SUSTAIN", 50), curved("RELEASE", 1, 20000, 300), knob("VELO", 0), knob("KEY", 0), range("TIME AMT", -100, 100, 50), knob("AGE", 25) },
    };
    pub fn process(e: *Adsr, m: *Module, in: *const Inputs, moved: bool, from: usize, to: usize) void {
        const s = m.smooth;
        if (moved) {
            // Two chips can be as far apart as three quarters and four thirds.
            var speed: [3]V = undefined;
            for (&speed, e.own) |*x, own| x.* = w.exp2(own * all(0.0041 * s[7]));
            e.setup = core.Adsr.setup(@exp2(s[0]) / 1000, @exp2(s[1]) / 1000, s[2] / 100, @exp2(s[3]) / 1000, m.rate, speed);
        }
        const timed = in.count[3] > 0 or in.count[4] > 0 and s[5] > 0;
        for (from..to) |i| {
            // High notes are over sooner, as in the piano.
            const faster = if (timed) w.exp2(hurry(first(in, 3, i), s[6]) + first(in, 4, i) * all(s[5] / 100)) else all(1);
            const y = e.circuit.tick(&e.setup, first(in, 0, i) >= all(0.5), first(in, 1, i) >= all(0.5), faster);
            const touch = if (in.count[2] == 0) all(1) else all(1 - s[4] / 100) + first(in, 2, i) * all(s[4] / 100);
            give(m, 0, in.voices, i, y * touch, y);
            give(m, 1, in.voices, i, all(1) - y * touch, y);
        }
    }
};

pub const Vca = struct {
    ramps: Ramps(6) = .{},
    pub const about = Module.Descriptor{
        .name = "CEM3360 VCA",
        .what = "Amplifier with pan",
        .words = "sequential curtis prophet vs pan stereo spread",
        .in = &.{ audio("In"), cv("CV"), cv("Velo"), cv("Pan") },
        .out = &.{audio("Out")},
        .params = &.{ range("LEVEL", 0, 400, 100), knob("CV AMT", 100), knob("VELO", 60), range("DRIVE DB", -24, 24, 0), choice("LAW", &.{ "Linear", "Decibels" }, 0), range("PAN", -100, 100, 0), range("PAN AMT", -100, 100, 50) },
    };
    pub fn process(x: *Vca, m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const s = m.smooth;
        const r = &x.ramps;
        if (from == 0) r.begin(.{ s[0] / 100, s[1] / 100, s[2] / 100, 0.15 * gains(s[3]), s[5] / 100, s[6] / 100 }, ctx.frames);
        const by_decibels = m.nearest(4) == 1;
        for (from..to) |i| {
            // Without a cable there is nothing to close it.
            const follows = if (in.count[1] == 0) all(0) else r.get(1, i);
            const touch = if (in.count[2] == 0) all(0) else r.get(2, i);
            const open = core.loudness(all(1) - follows + follows * unit(first(in, 1, i)), by_decibels);
            const bias = r.get(0, i) * open * (all(1) - touch + touch * unit(first(in, 2, i)));
            const place = core.sides(r.get(4, i) + first(in, 3, i) * r.get(5, i));
            const y = lanes(in, 0, i);
            const drive = r.one(3, i);
            give(m, 0, in.voices, i, small.amplify(y[0], bias * place[0], drive), small.amplify(y[1], bias * place[1], drive));
        }
    }
};

/// Poly-Mod: an envelope and the second oscillator, each through a knob of its
/// own, on their way to the first oscillator and the filter. As every voice has
/// this for itself, chords can growl without getting in each other's way.
pub const PolyMod = struct {
    ramps: Ramps(6) = .{},
    pub const about = Module.Descriptor{
        .name = "Poly-Mod",
        .what = "FM and sweeps per voice",
        .words = "sequential prophet modulation matrix audio rate",
        .in = &.{ cv("Env"), audio("Osc B"), cv("Aux"), cv("Depth") },
        .out = &.{ cv("Freq"), cv("Width"), cv("Filter") },
        .params = &.{ range("ENV", -100, 100, 50), range("OSC B", -100, 100, 25), range("AUX", -100, 100, 100), range("FREQ", -60, 60, 24), range("WIDTH", -100, 100, 0), range("FILTER", -100, 100, 0) },
    };
    pub fn process(x: *PolyMod, m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const s = m.smooth;
        const r = &x.ramps;
        if (from == 0) r.begin(.{ s[0] / 100, s[1] / 100, s[2] / 100, s[3] / 12, s[4] / 100, s[5] / 100 }, ctx.frames);
        for (from..to) |i| {
            var sum = all(0);
            for (0..3) |k| if (in.count[k] > 0) {
                sum += finite(first(in, k, i)) * r.get(k, i);
            };
            if (in.count[3] > 0) sum *= finite(first(in, 3, i));
            for (0..3) |k| give(m, k, in.voices, i, sum * r.get(3 + k, i), sum);
        }
    }
};

pub const Mixer = struct {
    ramps: Ramps(9) = .{},
    seen: Seen = .{},
    pub const about = Module.Descriptor{
        .name = "Vector mixer",
        .what = "Four sounds and a stick",
        .words = "sequential prophet vs joystick morph wavestation",
        .in = &.{ audio("A"), audio("B"), audio("C"), audio("D"), cv("X"), cv("Y") },
        .out = &.{audio("Out")},
        .params = &.{ range("X", -100, 100, 0), range("Y", -100, 100, 0), range("X AMT", -100, 100, 100), range("Y AMT", -100, 100, 100), knob("VECTOR", 100), knob("A", 100), knob("B", 100), knob("C", 100), knob("D", 100), choice("LAW", &.{ "Linear", "Even power" }, 1) },
    };
    pub fn process(x: *Mixer, m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const r = &x.ramps;
        if (from == 0) {
            var goals: [9]f32 = undefined;
            for (&goals, m.smooth[0..9]) |*g, v| g.* = v / 100;
            r.begin(goals, ctx.frames);
        }
        const even = m.nearest(9) == 1;
        for (from..to) |i| {
            const across = r.get(0, i) + finite(first(in, 4, i)) * r.get(2, i);
            const up = r.get(1, i) + finite(first(in, 5, i)) * r.get(3, i);
            const parts = core.stick(across, up);
            // With VECTOR closed, the stick does nothing, and this is a mixer.
            const vector = r.get(4, i);
            var left = all(0);
            var right = all(0);
            for (parts, 0..) |part, k| if (in.count[k] > 0) {
                const gain = r.get(5 + k, i) * (all(1) - vector + vector * (if (even) @sqrt(part) else part));
                const y = lanes(in, k, i);
                left += y[0] * gain;
                right += y[1] * gain;
            };
            give(m, 0, in.voices, i, left, right);
            if (i + 1 < ctx.frames) continue;
            const at: [2][w.lanes]f32 = .{ across, up };
            for (0..in.voices) |v| if (in.asleep >> @intCast(v) & 1 == 0) x.seen.show(v, at[0][v], at[1][v]) else x.seen.at[v].store(Seen.nowhere, .monotonic);
            x.seen.clear(in.voices);
        }
    }
};

/// The mixer envelope of the Prophet VS, which moves the stick.
pub const Path = struct {
    circuit: core.Path = .{},
    setup: core.Path.Setup = .{},
    seen: Seen = .{},
    const points = core.Path.points;
    const speed = 3 * points + 1;
    const params_of = blk: {
        // Around the four corners and back to the middle.
        const at = [points][3]i32{ .{ -100, 0, 1 }, .{ 0, 100, 600 }, .{ 100, 0, 900 }, .{ 0, -100, 1400 }, .{ 0, 0, 800 } };
        var a: [3 * points + 3]Param = undefined;
        for (at, 0..) |p, k| {
            a[3 * k] = range(std.fmt.comptimePrint("X {d}", .{k}), -100, 100, p[0]);
            a[3 * k + 1] = range(std.fmt.comptimePrint("Y {d}", .{k}), -100, 100, p[1]);
            a[3 * k + 2] = curved(std.fmt.comptimePrint("TIME {d}", .{k}), 1, 30000, p[2]);
        }
        a[3 * points] = choice("LOOP", &.{ "Off", "3 → 0", "3 → 1", "3 → 2", "0 ←→ 3", "1 ←→ 3", "2 ←→ 3" }, 0);
        a[speed] = curved("SPEED %", 10, 1000, 100);
        a[speed + 1] = range("TIME AMT", -100, 100, 50);
        break :blk a;
    };
    pub const about = Module.Descriptor{
        .name = "Vector path",
        .what = "Moves the stick",
        .words = "sequential prophet vs envelope joystick loop",
        .in = &.{ cv("Gate"), cv("Time") },
        .out = &.{ cv("X"), cv("Y") },
        .params = &params_of,
    };
    pub fn process(x: *Path, m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const s = m.smooth;
        if (from == 0) {
            const rate = @exp2(s[speed]) / 100 * 1000 / m.rate;
            for (&x.setup.at, &x.setup.pace, 0..) |*at, *pace, k| {
                at.* = .{ s[3 * k] / 100, s[3 * k + 1] / 100 };
                pace.* = rate * @exp2(-s[3 * k + 2]);
            }
            x.setup.loop = @fromBackingInt(@intCast(m.nearest(3 * points)));
        }
        for (from..to) |i| {
            const faster: [w.lanes]f32 = if (in.count[1] == 0) @splat(1) else w.exp2(hurry(first(in, 1, i), s[speed + 1]));
            for (0..in.voices) |v| {
                const at = x.circuit.tick(&x.setup, v, in.cvAt(0, v, i) >= 0.5, faster[v]);
                for (at, m.out[0..2]) |y, *out| out.cv.data[v][i] = y;
                if (i + 1 < ctx.frames) continue;
                const voice = &x.circuit.voices[v];
                if (voice.open or voice.done < 1) x.seen.show(v, at[0], at[1]) else x.seen.at[v].store(Seen.nowhere, .monotonic);
            }
        }
        if (to == ctx.frames) x.seen.clear(in.voices);
    }
};

pub const Chip = struct {
    circuit: core.Cem3394,
    /// Keeps back the voltage that a cell leaves behind when it gives way.
    out: w.Pole = .{},
    ramps: Ramps(3) = .{},
    /// How far the cutoff and the resonance of each voice are off, from -1 to 1.
    own: [2]V,
    const volume = 4;
    comptime {
        std.debug.assert(volume == Module.shutter(.cem3394).?);
    }
    const wave = 6;
    pub const about = Module.Descriptor{
        .name = "CEM3394",
        .what = "A synth on a chip",
        .words = "sequential curtis six-trak multi-trak max split-8 voice",
        .in = &.{ cv("Pitch"), cv("FM"), cv("PWM"), cv("Cutoff"), cv("Volume"), audio("In") },
        .out = &.{ audio("Out"), audio("Osc") },
        .params = &(Vintage.pitch ++ Vintage.width ++ [_]Param{ choice("WAVE", &.{ "Triangle", "Both", "Saw", "Off" }, 2), knob("PULSE", 0), range("BALANCE", -100, 100, -100), curved("CUTOFF", 20, 20000, 900), knob("RESO", 30), range("CV AMT", -100, 100, 40), knob("KEY", 30), range("OSC FM", 0, 200, 0), range("LEVEL", 0, 400, 100), knob("AGE", 25) }),
    };
    pub fn process(x: *Chip, m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const s = m.smooth;
        const r = &x.ramps;
        const Core = core.Cem3394;
        if (from == 0) r.begin(.{ s[wave + 3], s[wave + 4] / 100, s[wave + 8] / 100 }, ctx.frames);
        const age = s[wave + 9] / 100;
        const setup = Core.Setup{
            .vco = .{ .age = age },
            .wave = @fromBackingInt(@intCast(m.nearest(wave))),
            .pulse = s[wave + 1] / 100,
            .balance = s[wave + 2] / 100,
            .wobble = s[wave + 7] / 100,
        };
        const tune = s[0] + s[1] / 12 + s[2] / 1200;
        const over = Core.over(m.rate);
        const slow = @tan(20.0 / 2.0 / m.rate);
        const rests = in.asleep | ~Vintage.used(in.voices);
        // Its filter would ring on, so a voice that rests is shut here.
        var awake: [w.lanes]f32 = undefined;
        for (&awake, 0..) |*a, v| a.* = @floatFromInt(~rests >> @intCast(v) & 1);
        var known: [w.lanes]f64 = @splat(std.math.nan(f64));
        var cycles: [w.lanes]f64 = @splat(0);
        var part: [w.lanes]f32 = @splat(0.5);
        for (from..to) |i| {
            for (0..in.voices) |v| if (rests >> @intCast(v) & 1 == 0) {
                const high = std.math.clamp(tune + in.cvAt(0, v, i) + in.cvAt(1, v, i) * s[3] * 0.02, -12, 7) + x.circuit.voices[v].wander(&setup.vco, m.rate);
                if (high != known[v]) {
                    known[v] = high;
                    cycles[v] = Vintage.middle * @exp2(high) / m.rate;
                }
                part[v] = std.math.clamp(s[4] / 100 + in.cvAt(2, v, i) * s[5] / 200, 0.01, 0.99);
            };
            const octaves = r.get(0, i) + first(in, 3, i) * all(s[wave + 5] * 0.08) + first(in, 0, i) * all(s[wave + 6] * 0.01) + x.own[0] * all(0.12 * age);
            const control = vcf.Control{ .k = unit(r.get(1, i)) * (all(1) + x.own[1] * all(0.06 * age)) * all(Core.top), .rate = m.rate * @as(f32, @floatFromInt(over)) };
            const outside = lanes(in, 5, i);
            const y = x.circuit.tick(&setup, &cycles, &part, finite((outside[0] + outside[1]) * all(0.5)), Vintage.hertz(octaves), &control, over, m.rate, rests);
            const open = if (in.count[volume] == 0) all(1) else unit(first(in, volume, i));
            const z = small.amplify(x.out.high(y, slow), r.get(2, i) * open * @as(V, awake), 0.15);
            give(m, 0, in.voices, i, z, z);
            give(m, 1, in.voices, i, x.circuit.osc, x.circuit.osc);
        }
    }
};
