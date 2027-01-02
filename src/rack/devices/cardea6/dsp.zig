//! Cardea6. Two always-running paths per note, one smoothed system selector.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const Vco = @import("analog").Vco;
const cv = v.cv;
const audio = v.audio;
const clamp = std.math.clamp;
const Self = @This();

pub const about = Module.Descriptor{
    .name = "Cardea6",
    .what = "Twin analog systems",
    .words = "analog matrix modular switch bank resonance ladder multimode",
    .in = &.{ cv("Pitch"), cv("Gate"), cv("Velo"), cv("Wheel"), cv("Press"), audio("Ext"), cv("B FM"), cv("PWM"), cv("Sweep"), cv("Q"), cv("Clock"), cv("Trigger") },
    .out = &.{ audio("Out"), audio("A"), audio("B"), audio("C"), audio("Ring"), audio("Filter"), cv("Env"), cv("LFO"), cv("Hold"), cv("Amp") },
    .params = &.{
        v.choice("SYSTEM", &.{ "Matrix", "Wire" }, 0),
        v.range("A TUNE", -36, 36, 0),
        v.range("A FINE", -100, 100, 0),
        v.choice("A WAVE", &.{ "Saw", "Pulse", "Tri", "Sine", "Stack" }, 0),
        v.range("A WIDTH", 5, 95, 43),
        v.knob("A LEVEL", 65),
        v.range("B TUNE", -36, 36, 0),
        v.range("B FINE", -100, 100, 7),
        v.choice("B WAVE", &.{ "Saw", "Pulse", "Tri", "Sine", "Stack" }, 1),
        v.range("B WIDTH", 5, 95, 43),
        v.knob("B LEVEL", 46),
        v.range("C TUNE", -36, 36, -12),
        v.range("C FINE", -100, 100, -5),
        v.choice("C WAVE", &.{ "Saw", "Pulse", "Tri", "Sine", "Stack" }, 2),
        v.range("C WIDTH", 5, 95, 43),
        v.knob("C LEVEL", 48),
        v.knob("RING", 13),
        v.knob("NOISE", 3),
        v.knob("EXT", 52),
        v.knob("DRIVE", 31),
        v.knob("FM", 5),
        v.curved("CUTOFF", 20, 20000, 530),
        v.knob("RESO", 43),
        v.range("TRACK", -100, 100, 55),
        v.range("ENV AMT", -100, 100, 46),
        v.choice("1047", &.{ "Low", "Band", "High", "Notch" }, 0),
        v.choice("2600 VCF", &.{ "Amber", "Silver" }, 0),
        v.knob("PING", 18),
        v.knob("END Q", 17),
        v.knob("DRIFT", 24),
        v.knob("TOLERANCE", 34),
        v.curved("F ATK", 1, 15000, 12),
        v.curved("F DEC", 1, 15000, 770),
        v.knob("F SUS", 35),
        v.curved("F REL", 1, 15000, 530),
        v.curved("V ATK", 1, 15000, 6),
        v.curved("V DEC", 1, 15000, 560),
        v.knob("V SUS", 78),
        v.curved("V REL", 1, 15000, 475),
        v.curved("LFO mHz", 30, 20000, 540),
        v.curved("S/H mHz", 50, 40000, 3250),
        v.curved("S/H LAG", 1, 2000, 104),
        v.knob("WHEEL", 47),
        v.knob("PRESS", 45),
        v.choice("B FM SRC", &.{ "Off", "LFO", "S/H", "Env", "Wheel", "Press", "VCO C" }, 1),
        v.choice("PWM SRC", &.{ "Off", "LFO", "S/H", "Env", "Wheel", "Press", "VCO C" }, 1),
        v.choice("SWEEP SRC", &.{ "Off", "LFO", "S/H", "Env", "Wheel", "Press", "VCO C" }, 2),
        v.choice("Q MOD SRC", &.{ "Off", "LFO", "S/H", "Env", "Wheel", "Press", "VCO C" }, 3),
        v.range("B FM AMT", -100, 100, 2),
        v.range("PWM AMT", -100, 100, 41),
        v.range("SWEEP AMT", -100, 100, 19),
        v.range("Q MOD AMT", -100, 100, 15),
        v.knob("VELOCITY", 65),
        v.knob("OUTPUT", 66),
        v.choice("SYNC", &.{ "Free", "B to A" }, 0),
        v.knob("BLEED", 12),
    },
};

fn sat(x: f32) f32 {
    return x / @sqrt(1 + x * x);
}
fn mix(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
fn coeff(ms: f32, rate: f32) f32 {
    return 1 - @exp(-4605.17 / (ms * rate));
}

const Time = struct {
    attack: f32,
    decay: f32,
    sustain: f32,
    release: f32,
    fn make(p: []const f32, rate: f32) Time {
        return .{ .attack = coeff(@exp2(p[0]), rate), .decay = coeff(@exp2(p[1]), rate), .sustain = p[2] * 0.01, .release = coeff(@exp2(p[3]), rate) };
    }
};
const Contour = struct {
    cap: f32 = 0,
    rising: bool = false,
    fn tick(c: *Contour, t: Time, on: bool, strike: bool) f32 {
        if (strike) c.rising = true;
        if (!on) {
            c.rising = false;
            c.cap += t.release * (0 - c.cap);
            if (c.cap < 0.000001) c.cap = 0;
        } else if (c.rising) {
            c.cap += t.attack * (1.01 - c.cap);
            if (c.cap >= 1) {
                c.cap = 1;
                c.rising = false;
            }
        } else c.cap += t.decay * (t.sustain - c.cap);
        return c.cap;
    }
};

// Two trapezoidal integrators with a damped feedback loop. The trigger
// injects charge directly into the band integrator, independent of the mixer.
const Resonator = struct {
    band: f32 = 0,
    low: f32 = 0,
    fn tick(c: *Resonator, input: f32, g: f32, q: f32, mode: i32, ping: f32) f32 {
        c.band += ping;
        const damping = 1.7 * @exp2(-6.9 * q);
        const bp = (c.band + g * (sat(input) - c.low)) / (1 + g * (g + damping));
        const lp = c.low + g * bp;
        c.band = clamp(2 * bp - c.band, -8, 8);
        c.low = clamp(2 * lp - c.low, -8, 8);
        const hp = sat(input) - lp - damping * bp;
        return sat(switch (mode) {
            1 => bp,
            2 => hp,
            3 => lp + hp,
            else => lp,
        });
    }
};

// Four RC sections with a nonlinear feedback amplifier. Reduce the
// trapezoidal cascade to y4 = feed*u + memory and solve the input voltage
// against the current sample. Each capacitor retains its own charge.
const FourPole = struct {
    z: [4]f32 = @splat(0),
    fn tick(c: *FourPole, input: f32, g: f32, q: f32, spread: f32, late: bool) f32 {
        var a: [4]f32 = undefined;
        var feed: f32 = 1;
        var memory: f32 = 0;
        inline for ([_]f32{ 0.024, -0.019, 0.011, -0.031 }, 0..) |delta, k| {
            const t = g * (1 + delta * spread);
            a[k] = t / (1 + t);
            memory = mix(c.z[k], memory, a[k]);
            feed *= a[k];
        }
        const feedback = q * (if (late) @as(f32, 3.85) else 4.12);
        const gain: f32 = if (late) 0.68 else 1.18;
        const drive = input * (1 + 0.55 * q) - feedback * memory;
        var u = drive / (1 + feedback * feed);
        inline for (0..3) |_| {
            const x = gain * (drive - feedback * feed * u);
            const slope = 1 / @sqrt(1 + x * x);
            u -= (u - x * slope / gain) / (1 + feedback * feed * slope * slope * slope);
        }
        inline for (0..4) |k| {
            const step = a[k] * (u - c.z[k]);
            u = c.z[k] + step;
            c.z[k] = u + step;
        }
        return u;
    }
};

const Path = struct {
    osc: [3]Vco = undefined,
    previous: f32 = 0,
    bias: f32 = 0,
    fn run(p: *Path, comptime modular: bool, s: []const f32, rate: f32, pitch: f32, noise: f32, ext: f32, mod: [4]f32, trim: f32) [5]f32 {
        const setup = Vco.Setup{ .model = if (modular) .curtis else .ramp, .age = s[29] * 0.01, .fall = if (modular) 0 else 2.1e-6, .bend = if (modular) 0 else 0.085 };
        var reset: ?f64 = null;
        var out: [5]f32 = undefined;
        var sum = ext * s[18] + noise * s[17];
        inline for (0..3) |j| {
            const osc = &p.osc[j];
            const base = 1 + j * 5;
            const off = s[base] / 12 + s[base + 1] / 1200 + trim * ([_]f32{ 0.003, -0.004, 0.002 })[j];
            const fm = if (j == 1) mod[0] * 0.25 + p.previous * s[20] * 0.01 else 0;
            const cycles = v.middle * @exp2(@as(f64, clamp(pitch + off + fm, -10, 7)) + osc.wander(&setup, rate)) / rate;
            const prior = osc.phase;
            const width = clamp(s[base + 3] * 0.01 + mod[1] * 0.45, 0.04, 0.96);
            const wave = osc.tick(&setup, cycles, width, if (j == 1) reset else null, rate);
            if (j == 0 and s[54] > 0 and osc.phase < prior) reset = clamp(osc.phase / @max(1e-9, osc.running), 0, 1);
            const tri = wave[2];
            const sine = tri * (1.5 - 0.5 * tri * tri);
            out[j] = switch (@as(i32, @intFromFloat(s[base + 2]))) {
                0 => wave[0],
                1 => wave[1],
                2 => tri,
                3 => sine,
                else => (wave[0] + wave[1] + sine) * 0.43,
            };
            sum += s[base + 4] * out[j];
        }
        p.previous = out[2];
        const leak = s[55] * 0.00035;
        out[3] = out[0] * out[1] + leak * (out[0] - out[1]);
        sum += s[16] * out[3];
        const drive = 1 + s[19] * 0.035;
        const x = sum * 0.006 * drive;
        // AC-coupled mixer. A small amount of neighbouring bus signal can
        // reach the modular summing node even with a level closed.
        const y = if (modular) sat(x + leak * (out[1] + out[2])) else sat(x * 1.2 + 0.045) - sat(0.045);
        p.bias += (y - p.bias) * (@as(f32, if (modular) 42 else 73) / rate);
        out[4] = (y - p.bias) / @sqrt(drive);
        return out;
    }
};
const Lane = struct {
    paths: [2]Path = @splat(.{}),
    filter: Resonator = .{},
    early: FourPole = .{},
    late: FourPole = .{},
    amp: Contour = .{},
    env: Contour = .{},
    random: u32 = 1,
    trim: f32 = 0,
    on: bool = false,
    trigger: bool = false,
    clock: bool = false,
    lfo: f64 = 0,
    phase: f64 = 0,
    hold: f32 = 0,
    slew: f32 = 0,
    voice: f32 = 0,
    revision: f32 = 0,
    started: bool = false,
    fn noise(l: *Lane) f32 {
        var r = l.random;
        r ^= r << 13;
        r ^= r >> 17;
        r ^= r << 5;
        l.random = r;
        return @as(f32, @floatFromInt(@as(i32, @bitCast(r)))) * (1.0 / 2147483648.0);
    }
};
lanes: [sig.voices]Lane = @splat(.{}),
pub fn create(alloc: std.mem.Allocator, id: u32) !*Self {
    Vco.prepare();
    const m = try alloc.create(Self);
    m.* = .{};
    for (&m.lanes, 0..) |*l, n| {
        l.random = (id *% 0x85ebca6b +% @as(u32, @intCast(n)) *% 0x9e3779b9) | 1;
        l.trim = l.noise();
        for (&l.paths) |*p| for (&p.osc, 0..) |*osc, j| {
            osc.* = .init(l.random +% @as(u32, @intCast(j)));
        };
    }
    return m;
}

pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    const ft = Time.make(s[31..35], rate);
    const vt = Time.make(s[35..39], rate);
    const lag = coeff(@exp2(s[41]), rate);
    const step = 1 / (rate * 0.016);
    const lfoStep = @exp2(s[39]) * 0.001 / rate;
    const clockStep = @exp2(s[40]) * 0.001 / rate;
    const mode = m.nearest(25);
    const pi: f32 = std.math.pi;
    for (x.lanes[0..in.voices], 0..) |*l, n| {
        if (!l.started) {
            l.voice = s[0];
            l.revision = s[26];
            l.started = true;
        }
        const trim = l.trim * s[30] * 0.01;
        for (from..to) |i| {
            l.voice += clamp(s[0] - l.voice, -step, step);
            l.revision += clamp(s[26] - l.revision, -step, step);
            const pitch = clamp(in.cvAt(0, n, i), -10, 7);
            const gate = in.cvAt(1, n, i) >= 0.5;
            const trig = in.cvAt(11, n, i) >= 0.5;
            const hit = (gate and !l.on) or (trig and !l.trigger);
            l.on = gate;
            l.trigger = trig;
            const env = l.env.tick(ft, gate, hit);
            const amp = l.amp.tick(vt, gate, hit);
            const velo = if (in.count[2] == 0) 1 else clamp(in.cvAt(2, n, i), 0, 1);
            const wheel = clamp(in.cvAt(3, n, i), 0, 1);
            const press = clamp(in.cvAt(4, n, i), 0, 1);
            const external = Module.finite(in.get(5, n, i));
            const ext = clamp((external[0] + external[1]) * 0.5, -4, 4);
            const noise = l.noise();
            const clock = in.cvAt(10, n, i) >= 0.5;
            l.phase += clockStep;
            if (if (in.count[10] != 0) clock and !l.clock else l.phase >= 1 or hit) l.hold = noise;
            l.phase -= @floor(l.phase);
            l.clock = clock;
            l.slew += (l.hold - l.slew) * lag;
            l.lfo += lfoStep;
            l.lfo -= @floor(l.lfo);
            const lfo = 1 - 4 * @abs(@as(f32, @floatCast(l.lfo)) - 0.5);
            const src = [_]f32{ 0, lfo, l.slew, env, wheel, press, mix(l.paths[0].previous, l.paths[1].previous, l.voice) };
            var mod: [4]f32 = undefined;
            inline for (0..4) |j| {
                const normal = src[@intFromFloat(s[44 + j])];
                mod[j] = s[48 + j] * 0.01 * (if (in.count[6 + j] != 0) clamp(in.cvAt(6 + j, n, i), -2, 2) else normal);
            }
            mod[1] += wheel * s[42] * 0.01 * lfo;
            const a = l.paths[0].run(true, s, rate, pitch, noise, ext, mod, trim);
            const b = l.paths[1].run(false, s, rate, pitch, noise, ext, mod, trim);
            const cutoff = @exp2(clamp(s[21] + pitch * s[23] * 0.01 + env * s[24] * 0.06 + mod[2] * 4 + press * s[43] * 0.04 + trim * 0.09, 3, 15));
            const hz = @min(cutoff, rate * 0.41);
            const g = @tan(pi * hz / rate);
            const q = clamp(s[22] * 0.01 + mod[3] * 0.6, 0, 1);
            const resonance = mix(s[28] * 0.01, q, if (gate) 1 else env);
            const modular = l.filter.tick(a[4], g, resonance, mode, if (hit) s[27] * 0.015 else 0);
            const early = l.early.tick(b[4], g, q, trim, false);
            const late = l.late.tick(b[4], @tan(pi * @min(hz, 12000) / rate), q, trim, true);
            const semi = mix(early, late, l.revision);
            const level = mix(1, velo, s[52] * 0.01) * s[53] * 0.01;
            const out = mix(modular * amp, sat(semi * 1.4) * amp * (0.48 + 0.52 * amp), l.voice);
            m.out[0].audio.data[n][i] = sig.both(out * level * 0.57);
            inline for (0..4) |j| m.out[1 + j].audio.data[n][i] = sig.both(mix(a[j], b[j], l.voice));
            m.out[5].audio.data[n][i] = sig.both(mix(modular, semi, l.voice));
            m.out[6].cv.data[n][i] = env;
            m.out[7].cv.data[n][i] = lfo;
            m.out[8].cv.data[n][i] = l.slew;
            m.out[9].cv.data[n][i] = amp;
        }
    }
}
