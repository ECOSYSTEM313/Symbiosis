//! Moog's modules that do more than one circuit alone: the two filters 904A and
//! 904B with the coupler that makes one of them, and the contour generator 911.
//! The waves of the oscillators are here too, as their panels name them. Each
//! works on all voices at once.
const std = @import("std");
const analog = @import("analog");
const sig = @import("../../signal.zig");
const Module = @import("../../module.zig");
const Vintage = @import("../../vintage.zig");
const Prophet = @import("../../prophet.zig");
const w = analog.wide;
const vcf = analog.vcf;
const core = analog.vesta1;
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

/// What the switch of a Minimoog adds up: the saw, the pulse and the triangle,
/// and where the pulse ends. Two volts are one. The third oscillator has a saw
/// that falls in place of the shark's tooth.
pub const Wave = struct { name: []const u8, mix: [3]f32, width: f32 = 0.5 };
pub const waves = [_]Wave{
    .{ .name = "Triangle", .mix = .{ 0, 0, 0.85 } },
    .{ .name = "Shark", .mix = .{ 0.1685, 0, 0.7065 } },
    .{ .name = "Saw", .mix = .{ 1, 0, 0 } },
    .{ .name = "Falling", .mix = .{ -1, 0, 0 } },
    .{ .name = "Square", .mix = .{ 0, 0.875, 0 } },
    .{ .name = "Wide", .mix = .{ 0, 0.875, 0 }, .width = 0.31 },
    .{ .name = "Narrow", .mix = .{ 0, 0.875, 0 }, .width = 0.19 },
};
pub const wave_names = blk: {
    var a: [waves.len][]const u8 = undefined;
    for (&a, waves) |*to, x| to.* = x.name;
    break :blk a;
};
/// These go down as far as a slow vibrato.
pub const pitch = [_]Param{range("OCTAVE", -11, 4, 0)} ++ Vintage.pitch[1..].*;

/// The 904A is a ladder, the 904B a highpass. The coupler 904C puts one behind
/// the other, which leaves a band, or both side by side, which leaves a gap. Its
/// two knobs move them together and apart.
pub const Coupler = struct {
    low: [2]vcf.Bank(vcf.Ladder904) = @splat(.{}),
    high: [2]vcf.Bank(core.Drains) = @splat(.{}),
    /// Which of the two filters ran in the last block.
    ran: [2]bool = @splat(false),
    /// The right channel only runs once it differs.
    stereo: bool = false,
    ramps: Prophet.Ramps(7) = .{},
    /// How far the parts of each voice are off, from -1 to 1: the four capacitors
    /// of the ladder, both cutoffs and the resonance.
    own: [7]V,
    const Mode = enum { low, high, band, gap };
    /// A full sound at the ladder, behind 8.2k and 1k and its two resistors.
    const full = 0.4;
    pub const about = Module.Descriptor{
        .name = "Vesta1 VCF",
        .what = "Ladder network",
        .words = "904a 904b 904c lowpass highpass bandpass notch coupler ladder filter",
        .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Reso"), cv("Width") },
        .out = &.{audio("Out")},
        .params = &.{
            choice("MODE", &.{ "Low pass", "High pass", "Band pass", "Band reject" }, 0),
            curved("CUTOFF", 20, 20000, 900),
            knob("RESO", 30),
            range("CV AMT", -100, 100, 40),
            knob("KEY", 30),
            range("DRIVE DB", -24, 24, 0),
            .{ .name = "WIDTH", .max = 80, .initial = 20, .digits = 1 },
            range("WIDTH CV", -100, 100, 50),
            knob("AGE", 25),
        },
    };
    pub fn process(x: *Coupler, m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const s = m.smooth;
        const r = &x.ramps;
        const mode: Mode = @fromBackingInt(@intCast(m.nearest(0)));
        const uses = [2]bool{ mode != .high, mode != .low };
        const age = s[8] / 100;
        if (from == 0) {
            r.begin(.{ s[1], s[2] / 100, s[3] * 0.08, s[4] / 100, gains(s[5]), s[6] / 20, s[7] * 0.04 }, ctx.frames);
            // One that was left out does not come back with old sound.
            if (uses[0] and !x.ran[0]) x.low = @splat(.{});
            if (uses[1] and !x.ran[1]) x.high = @splat(.{});
            x.ran = uses;
            for (&x.low) |*bank| for (&bank.core.skew, x.own[0..4]) |*skew, own| {
                skew.* = all(1) + own * all(0.05 * age);
            };
        }
        const over = vcf.Bank(vcf.Ladder904).over(m.rate);
        const rate = m.rate * @as(f32, @floatFromInt(over));
        const eager = all(1) + x.own[6] * all(0.06 * age);
        for (from..to) |i| {
            const middle = r.get(0, i) + finite(first(in, 1, i)) * r.get(2, i) + finite(first(in, 2, i)) * r.get(3, i);
            // Half of the way between the two cutoffs.
            const apart = if (mode == .low or mode == .high) all(0) else @min(all(5), @max(all(0), r.get(5, i) + finite(first(in, 4, i)) * r.get(6, i)));
            // A band is what the one leaves above the other, and a gap what neither
            // of them lets through.
            const way = if (mode == .gap) -apart else apart;
            const low_hz = Vintage.hertz(middle + way + x.own[4] * all(0.12 * age));
            const high_hz = Vintage.hertz(middle - way + x.own[5] * all(0.12 * age));
            const reso = unit(r.get(1, i) + finite(first(in, 3, i)));
            const control = vcf.Control{ .k = reso * all(vcf.Ladder904.top) * eager, .rate = rate };
            // The highpass has no resonance of its own beside the other one.
            const alone = vcf.Control{ .k = if (mode == .high) reso * all(core.Drains.top) * eager else all(0), .rate = rate };
            // The closer they are, the less gets through both of them.
            const lost = all(1) + w.exp2(apart * all(-2));
            const make = if (mode == .band) lost * lost * lost * lost else all(1);
            const drive = r.get(4, i);
            const into = [2]V{ drive * all(full), drive * all(core.Drains.full) };
            const sound = lanes(in, 0, i);
            const left = finite(sound[0]);
            const right = finite(sound[1]);
            if (!x.stereo and w.largest(left - right) > 0) {
                x.stereo = true;
                x.low[1] = x.low[0];
                x.high[1] = x.high[0];
            }
            var y = [2]V{ left, right };
            const sides: usize = if (x.stereo) 2 else 1;
            for (y[0..sides], x.low[0..sides], x.high[0..sides]) |*v, *low, *high| {
                const top = if (uses[1]) high.tick(v.* * into[1], high_hz, &alone, over) / into[1] else all(0);
                const under = if (uses[0]) low.tick((if (mode == .band) top else v.*) * into[0], low_hz, &control, over) / into[0] else all(0);
                v.* = switch (mode) {
                    .low => under,
                    .high => top,
                    .band => under * make,
                    .gap => under + top,
                };
            }
            give(m, 0, in.voices, i, y[0], y[sides - 1]);
        }
    }
};

/// The contour generator 911 as a module, with the delay of the 911A in front of
/// it, and with the hold and the loop of its descendants.
pub const Contour = struct {
    circuit: core.Contour = .{},
    setup: core.Contour.Setup = undefined,
    /// How fast the attack, the decay and the release of each voice are, from -1
    /// to 1.
    own: [3]V,
    const Loop = enum { off, held, always };
    pub const about = Module.Descriptor{
        .name = "Vesta1 Env",
        .what = "With delay and loop",
        .words = "moog modular contour generator 911a trigger hold adsr dahdsr lfo",
        .in = &.{ cv("Gate"), cv("Trigger"), cv("Velo"), cv("Time"), cv("Pitch") },
        .out = &.{ cv("Env"), cv("Inverse") },
        .params = &.{
            curved("DELAY", 1, 10000, 1),
            curved("ATTACK", 1, 20000, 4),
            curved("HOLD", 1, 10000, 1),
            curved("DECAY", 1, 20000, 600),
            knob("SUSTAIN", 50),
            curved("RELEASE", 1, 20000, 300),
            choice("LOOP", &.{ "Off", "While held", "Always" }, 0),
            knob("VELO", 0),
            knob("KEY", 0),
            range("TIME AMT", -100, 100, 50),
            knob("AGE", 25),
        },
    };
    pub fn process(e: *Contour, m: *Module, in: *const Inputs, moved: bool, from: usize, to: usize) void {
        const s = m.smooth;
        const loop: Loop = @fromBackingInt(@intCast(m.nearest(6)));
        if (moved) {
            var speed: [3]V = undefined;
            for (&speed, e.own) |*x, own| x.* = w.exp2(own * all(0.0041 * s[10]));
            const ms = struct {
                fn f(octaves: f32) f32 {
                    return @exp2(octaves) / 1000;
                }
            }.f;
            e.setup = core.Contour.setup(.{ .delay = ms(s[0]), .attack = ms(s[1]), .hold = ms(s[2]), .decay = ms(s[3]), .sustain = s[4] / 100, .release = ms(s[5]), .loops = loop != .off }, m.rate, speed);
        }
        const timed = in.count[3] > 0 or in.count[4] > 0 and s[8] > 0;
        for (from..to) |i| {
            const faster = if (timed) w.exp2(Prophet.hurry(first(in, 3, i), s[9]) + first(in, 4, i) * all(s[8] / 100)) else all(1);
            // One that never rests takes a key as a push.
            const key = first(in, 0, i) >= all(0.5);
            const push = first(in, 1, i) >= all(0.5);
            const y = e.circuit.tick(&e.setup, if (loop == .always) @splat(true) else key, if (loop == .always) key | push else push, faster);
            const touch = if (in.count[2] == 0) all(1) else all(1 - s[7] / 100) + first(in, 2, i) * all(s[7] / 100);
            give(m, 0, in.voices, i, y * touch, y);
            give(m, 1, in.voices, i, all(1) - y * touch, y);
        }
    }
};
