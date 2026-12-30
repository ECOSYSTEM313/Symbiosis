//! The Roland SH-101. The values come from its service notes of November 1982
//! and from the schematic that Open Music Labs corrected. All voltages count
//! from the reference of 5 volts that the instrument uses as its ground.
const std = @import("std");
const m = @import("math.zig");
const c = @import("circuits.zig");
const Cem3340 = @import("cem3340.zig");
const Ir3109 = @import("ir3109.zig");
const ba662 = @import("ba662.zig");
const Half = @import("decimate.zig").Half;
const V4 = m.V4;
const Sh101 = @This();

pub const Shape = enum { triangle, square, random, noise };
pub const Source = enum { lfo, manual, envelope };
pub const Sub = enum { octave, two, narrow };
/// What starts the envelope: every key, only the first of several, or the LFO.
/// The last two also let the lowest key win instead of the last one.
pub const Trigger = enum { every, gate, lfo };
pub const Slide = enum { off, auto, on };
/// Sliders run from 0 to 1, times are in seconds.
pub const Params = struct {
    rate: f64 = 5,
    shape: Shape = .triangle,
    vibrato: f64 = 0,
    /// 16', 8', 4' and 2'.
    range: u2 = 1,
    /// In octaves.
    tune: f64 = 0,
    width: f64 = 0,
    width_from: Source = .manual,
    pulse: f64 = 0,
    saw: f64 = 1,
    sub: f64 = 0,
    sub_shape: Sub = .octave,
    noise: f64 = 0,
    cutoff: f64 = 1000,
    resonance: f64 = 0,
    envelope: f64 = 0,
    wobble: f64 = 0,
    keys: f64 = 0,
    /// The amplifier follows the keys instead of the envelope.
    gated: bool = false,
    trigger: Trigger = .every,
    attack: f64 = 0.0015,
    decay: f64 = 0.3,
    sustain: f64 = 0.5,
    release: f64 = 0.1,
    glide: f64 = 0,
    slide: Slide = .off,
    volume: f64 = 1,
    /// How much the strength of a key counts. The original has no such thing.
    touch: f64 = 0,
    /// How far the parts are from what is printed on them.
    age: f64 = 0,
};

/// What each source delivers at the top of its slider, and the resistor that
/// leads from there to the filter, whose own is 68k.
const own = 68e3;
const loads = V4{ 680e3, 470e3, 820e3, 150e3 };
const pulse_low = 0.1 - 5.0;
const pulse_high = 10.95 - 5.0;
/// The two halves of the divider: both low, one high, both high through two diodes.
const sub_volts = 15.0 * 100 / 147.0;
const narrow_volts = [3]f64{ 0, 14.4 * 100 / 147.0, 14.4 * 100 / 123.5 };
const noise_volts = 1.0;
/// 560 ohms against two resistors of 68k. The first stage has more to feed.
const share = 0.0081017;
const nominal = Ir3109.Parts{ .share = .{ 0.007826, share, share, share } };
/// From the filter, and from the resonance slider, into the amplifier.
const amp_share = 1.0 / 152.0;
/// The amplifier opens once the envelope is above a junction's voltage.
const junction = c.Junction{ .start = 0.6 / 5.5, .knee = 0.026 / 5.5 };
/// How far the capacitor of the envelope would go in relation to where it stops.
const aim = 1.745;
/// The ends of the modulation sliders, in octaves.
const envelope_reach = 12.0;
const wobble_reach = 5.0;
const vibrato_reach = 2.5;
const loudness = 0.42;

/// The way back that makes the filter resonate: an amplifier of 1.6 behind the
/// slider, then 5.6k, two diodes against each other and 15k. The diodes, not
/// the filter, decide how loud it whistles.
pub const Loop = struct {
    drive: f64,
    const Point = struct { volts: f64, slope: f64 };
    const per_volt = 32;
    const last = 16 * per_volt;
    const saturation = 2.52e-9;
    const spread = 1.752 * m.thermal;
    const into = 5.6e3;
    const out = 15e3;
    const table: [last + 1]Point = blk: {
        @setEvalBranchQuota(1000000);
        var t: [last + 1]Point = undefined;
        var v: f64 = 0;
        for (&t, 0..) |*p, i| {
            const u = @as(f64, @floatFromInt(i)) / per_volt;
            // Kirchhoff's law at the diodes, by Newton's method.
            var slope: f64 = 0;
            for (0..12) |_| {
                const e = @exp(v / spread);
                const through = saturation * (e - 1 / e);
                slope = 1.0 / into + 1.0 / out + saturation * (e + 1 / e) / spread;
                v -= (v / out + (v - u) / into + through) / slope;
            }
            p.* = .{ .volts = v * own / out, .slope = own / out / into / slope };
        }
        break :blk t;
    };
    pub fn init(resonance: f64) Loop {
        return .{ .drive = 1.6 * resonance };
    }
    pub fn at(l: Loop, y: f64) Point {
        const u = @abs(y) * l.drive * per_volt;
        const i: usize = @intFromFloat(@min(u, last - 1));
        const a = table[i];
        const b = table[i + 1];
        const t = @min(u - @as(f64, @floatFromInt(i)), 1);
        // A cubic through both points with both slopes.
        const da = a.slope / per_volt;
        const db = b.slope / per_volt;
        const d = b.volts - a.volts;
        const c2 = 3 * d - 2 * da - db;
        const c3 = da + db - 2 * d;
        const volts = a.volts + t * (da + t * (c2 + t * c3));
        return .{ .volts = std.math.copysign(volts, y), .slope = (da + t * (2 * c2 + 3 * t * c3)) * per_volt * l.drive };
    }
};

const Key = struct { pitch: u7, velocity: f64 };
/// Deviations of the parts, drawn once for each instrument.
const Draw = struct { farads: V4, offset: V4, scale: f64, tune: f64, width: f64, times: V4, leak: f64 };
/// What a hand on a slider moves. It arrives a little later, without steps.
const Hand = struct {
    /// Of the mixer, at the filter.
    sources: V4 = @splat(0),
    /// Vibrato, wobble and envelope in octaves, and the share of the keys.
    depths: V4 = @splat(0),
    /// Cutoff in octaves above 1 Hz, resonance, volume, pulse width.
    rest: V4 = @splat(0),
};

p: Params = .{},
rate: f64,
over: usize,
random: m.Random,
draw: Draw,
parts: Ir3109.Parts = nominal,
goal: Hand = .{},
now: Hand = .{},
reach: f64,
oscillator: Cem3340 = .{},
divider: c.Divider = .{},
sub: Cem3340.Edges = .{},
noise: c.Noise = .{},
noise_setup: c.Noise.Setup,
filter: Ir3109 = .{},
into_filter: c.Coupling = .{},
into_amp: c.Coupling = .{},
into_jack: c.Coupling = .{},
slow_leak: f64,
jack_leak: f64,
half: Half(4, 0.29) = .{},
quarter: Half(8, 0.0833) = .{},
envelope: c.Envelope = .{},
setup: c.Envelope.Setup = undefined,
lfo: c.Lfo = .{},
/// Keys that are down, oldest first.
down: [32]Key = undefined,
count: usize = 0,
/// The voltage of the key that sounds, one per octave above the C two octaves
/// below the middle one, and the same on its way through the portamento.
target: f64 = 2,
/// How far each key is from its usual pitch, in half steps.
keyboard: *const [128]f32 = &@splat(0),
volts: f64 = 2,
glide: f64 = 0,
velocity: f64 = 1,
/// The amplifier's control voltage when it follows the keys.
door: f64 = 0,
door_open: f64,
door_shut: f64,
/// Slow changes of the oscillator's temperature, in octaves.
drift: f64 = 0,
clock: u32 = 0,
/// The frequency per inner sample and the tuning of the filter where the last frame ended.
cycles: f64 = 0,
tuning: f64 = 0,
fresh: bool = true,

pub fn init(rate: f64, seed: u32) Sh101 {
    const over: usize = if (rate < 64000) 4 else 2;
    const inner = rate * @as(f64, @floatFromInt(over));
    var random = m.Random.init(seed);
    const four = struct {
        fn f(r: *m.Random) V4 {
            return .{ r.bipolar(), r.bipolar(), r.bipolar(), r.bipolar() };
        }
    }.f;
    const draw = Draw{ .farads = four(&random), .offset = four(&random), .scale = random.bipolar(), .tune = random.bipolar(), .width = random.bipolar(), .times = four(&random), .leak = random.bipolar() };
    var s = Sh101{
        .rate = rate,
        .over = over,
        .random = random,
        .draw = draw,
        .reach = 1 - m.remains(1 / rate, 0.004),
        .noise_setup = .init(3000, inner),
        // Capacitors of 10 uF against the mixer's resistors, the amplifier's and the jack's.
        .slow_leak = 1 - m.remains(1 / inner, 0.85),
        .jack_leak = 1 - m.remains(1 / rate, 0.1),
        .door_open = 1 - m.remains(1 / rate, 0.00041),
        .door_shut = 1 - m.remains(1 / rate, 0.00155),
    };
    s.set(&.{});
    return s;
}
/// New settings. Cheap enough for every block.
pub fn set(s: *Sh101, p: *const Params) void {
    s.p = p.*;
    const d = &s.draw;
    s.parts.farads = m.all(1) + d.farads * m.all(0.05 * p.age);
    s.parts.offset = d.offset * m.all(0.06 * p.age);
    s.goal.sources = m.slider(.{ p.pulse, p.saw, p.sub, p.noise }, loads) * m.all(own) / loads;
    s.goal.depths = .{ m.taper(p.vibrato) * vibrato_reach, m.taper(p.wobble) * wobble_reach, p.envelope * envelope_reach, p.keys };
    s.goal.rest = .{ @log2(std.math.clamp(p.cutoff, 5, 40000)), p.resonance, p.volume * (1 - p.touch * (1 - s.velocity)), p.width };
    // The pots of 1M get their times from a capacitor of 4.7 uF, whose own error is the largest.
    const near = m.all(1) + d.times * m.all(0.12 * p.age);
    const dt = 1 / s.rate;
    // The attack ends where the peak is, the others where the amplifier closes.
    s.setup = .{
        .attack = m.remains(dt, p.attack * near[0] / @log(aim / (aim - 1))),
        .decay = m.remains(dt, p.decay * near[1] / 2.13),
        .release = m.remains(dt, p.release * near[2] / 2.13),
        .sustain = p.sustain,
        .aim = aim,
    };
    s.glide = if (p.glide > 0.0005) 1 - m.remains(dt, p.glide * near[3] / 3) else 1;
}
/// Keys that are held go to where the keyboard has them now.
pub fn retune(s: *Sh101) void {
    if (s.count > 0) s.choose();
}
pub fn on(s: *Sh101, pitch: u7, velocity: f64) void {
    s.forget(pitch);
    const legato = s.count > 0;
    if (s.count == s.down.len) s.forget(s.down[0].pitch);
    s.down[s.count] = .{ .pitch = pitch, .velocity = velocity };
    s.count += 1;
    s.choose();
    if (s.p.slide == .off or s.p.slide == .auto and !legato) s.volts = s.target;
    if (s.p.trigger == .every) s.envelope.trigger();
    if (s.p.trigger == .lfo) s.lfo.reset();
}
pub fn off(s: *Sh101, pitch: u7) void {
    s.forget(pitch);
    if (s.count == 0) return;
    s.choose();
    if (s.p.slide == .off) s.volts = s.target;
}
pub fn clear(s: *Sh101) void {
    s.count = 0;
}
fn forget(s: *Sh101, pitch: u7) void {
    for (s.down[0..s.count], 0..) |k, i| if (k.pitch == pitch) {
        s.count -= 1;
        std.mem.copyForwards(Key, s.down[i..s.count], s.down[i + 1 .. s.count + 1]);
        return;
    };
}
/// The last key that is down, or the lowest one.
fn choose(s: *Sh101) void {
    var best = s.down[s.count - 1];
    if (s.p.trigger != .every) for (s.down[0..s.count]) |k| {
        if (k.pitch < best.pitch) best = k;
    };
    s.target = (@as(f64, @floatFromInt(best.pitch)) - 36 + s.keyboard[best.pitch]) / 12;
    s.velocity = best.velocity;
    s.goal.rest[2] = s.p.volume * (1 - s.p.touch * (1 - s.velocity));
}
fn subVolts(s: *const Sh101) f64 {
    return switch (s.p.sub_shape) {
        .octave => if (s.divider.first) sub_volts else 0,
        .two => if (s.divider.second) sub_volts else 0,
        .narrow => narrow_volts[@as(usize, @intFromBool(s.divider.first)) + @intFromBool(s.divider.second)],
    };
}
/// The direct voltage that the capacitor in front of the filter holds back.
fn mean(s: *const Sh101, width: f64) f64 {
    const w = std.math.clamp(width, 0, 1);
    const sub: f64 = switch (s.p.sub_shape) {
        .narrow => (narrow_volts[1] * 2 + narrow_volts[2]) / 4,
        else => sub_volts / 2.0,
    };
    return @reduce(.Add, s.now.sources * V4{ pulse_low * w + pulse_high * (1 - w), Cem3340.ramp / 2.0, sub, 0 });
}
/// Nobody would hear a difference if it stood still.
pub fn silent(s: *const Sh101) bool {
    return s.count == 0 and (if (s.p.gated) s.door < 1e-5 else s.envelope.voltage < 0.05) and s.goal.rest[1] < 0.7;
}
/// One frame. `pitch` and `cutoff` come from outside, in octaves.
pub fn tick(s: *Sh101, pitch: f64, cutoff: f64) f32 {
    const p = &s.p;
    if (s.fresh) s.now = s.goal;
    s.now.sources += (s.goal.sources - s.now.sources) * m.all(s.reach);
    s.now.depths += (s.goal.depths - s.now.depths) * m.all(s.reach);
    s.now.rest += (s.goal.rest - s.now.rest) * m.all(s.reach);
    const resonance = s.now.rest[1];

    s.lfo.tick(p.rate / s.rate, &s.random);
    const mod: f64 = switch (p.shape) {
        .triangle => s.lfo.triangle(),
        .square => if (s.lfo.high()) 1 else -1,
        .random => s.lfo.value,
        .noise => s.noise.b * 0.4,
    };
    s.envelope.gate(s.count > 0 and (p.trigger != .lfo or s.lfo.high()));
    const env = s.envelope.tick(&s.setup);
    s.door += if (s.count > 0) (1 - s.door) * s.door_open else -s.door * s.door_shut;
    const bias = if (p.gated) s.door else junction.at(env);

    // It wanders by two cents or so, over some seconds.
    if (s.clock % 64 == 0) {
        const way = 64 / s.rate / 4;
        s.drift += s.random.bipolar() * 0.0017 * @sqrt(6 * way) - s.drift * way;
    }
    s.clock +%= 1;
    s.volts += (s.target - s.volts) * s.glide;
    const wrong = (s.draw.tune * 0.004 + s.draw.scale * 0.0025 * (s.volts - 2) + s.drift) * p.age;
    const octaves = s.volts - 2 + @as(f64, @floatFromInt(p.range)) - 1 + p.tune + pitch + wrong + s.now.depths[0] * mod;
    const inner = s.rate * @as(f64, @floatFromInt(s.over));
    const cycles = 261.625565 * @exp2(std.math.clamp(octaves, -8, 6.2)) / inner;
    const open = s.now.rest[0] + @reduce(.Add, s.now.depths * V4{ 0, mod, env, s.volts }) + cutoff;
    // The converter runs out of current a little above the top of the slider.
    const tuning = Ir3109.tune(@exp2(std.math.clamp(open, 2, 15)), inner);
    const depth = s.now.rest[3] * switch (p.width_from) {
        .lfo => 0.5 + 0.5 * mod,
        .manual => 1,
        .envelope => env,
    };
    const width = 0.5 * (1 - depth) + s.draw.width * 0.01 * p.age;
    if (s.fresh) {
        s.fresh = false;
        s.cycles = cycles;
        s.tuning = tuning;
        s.into_filter.voltage = s.mean(width);
    }
    const share_of = 1 / @as(f64, @floatFromInt(s.over));
    const cycles_step = (cycles - s.cycles) * share_of;
    const tuning_step = (tuning - s.tuning) * share_of;
    const loop = Loop.init(resonance);
    const idle = s.silent();
    if (idle) s.into_filter.voltage = s.mean(width);
    var made: [4]f64 = @splat(0);
    for (made[0..s.over]) |*y| {
        s.cycles += cycles_step;
        s.tuning += tuning_step;
        const o = s.oscillator.tick(s.cycles, width);
        const before = s.subVolts();
        if (o.reset) |since| {
            s.divider.clock();
            s.sub.step(s.subVolts() - before, since);
        }
        const low = s.sub.next(s.subVolts());
        // The oscillator never stops, but the rest may.
        if (idle) continue;
        const hiss = s.noise.tick(&s.noise_setup, &s.random);
        const mixed = @reduce(.Add, s.now.sources * V4{ pulse_high - o.pulse * (pulse_high - pulse_low), o.saw, low, hiss * noise_volts });
        const x = s.into_filter.tick(mixed, s.slow_leak);
        const z = s.filter.tick(&s.parts, x, s.tuning, loop);
        // The slider for the resonance also adds to what the amplifier gets.
        const w = s.into_amp.tick(z * (1 + resonance), s.slow_leak);
        y.* = ba662.tick(w + s.draw.leak * 0.05 * p.age, amp_share, bias);
    }
    const y = if (s.over == 4) s.quarter.tick(s.half.tick(made[0], made[1]), s.half.tick(made[2], made[3])) else s.quarter.tick(made[0], made[1]);
    return @floatCast(s.into_jack.tick(y, s.jack_leak) * s.now.rest[2] * loudness);
}
