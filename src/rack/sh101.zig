//! The SH-101 as a module. It plays one note at a time, whatever arrives.
const std = @import("std");
const analog = @import("analog");
const midi = @import("midi");
const synth = @import("synth");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Synth = analog.Sh101;
const Param = Module.Param;
const Self = @This();

const Id = enum { rate, sync, wave, vibrato, range, tune, width, width_from, pulse, saw, sub, sub_shape, noise, cutoff, resonance, envelope, wobble, keys, cv, vca, trigger, attack, decay, sustain, release, glide, slide, volume, touch, age, bend, open, shake, press };
fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
/// Tenths of a millisecond.
fn time(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true, .digits = 1 };
}
pub const params = blk: {
    const all = std.enums.EnumArray(Id, Param).init(.{
        .rate = .{ .name = "LFO HZ", .min = 10, .max = 3000, .initial = 500, .log = true, .digits = 2 },
        .sync = choice("SYNC", &([_][]const u8{"Off"} ++ synth.lfo.division_names), 0),
        .wave = choice("LFO", &.{ "Triangle", "Square", "Random", "Noise" }, 0),
        .vibrato = knob("VCO MOD", 0),
        .range = choice("RANGE", &.{ "16'", "8'", "4'", "2'" }, 1),
        .tune = .{ .name = "TUNE", .min = -50, .max = 50, .initial = 0 },
        .width = knob("WIDTH", 0),
        .width_from = choice("PWM", &.{ "LFO", "Manual", "Env" }, 1),
        .pulse = knob("PULSE", 0),
        .saw = knob("SAW", 80),
        .sub = knob("SUB", 50),
        .sub_shape = choice("SUB TYPE", &.{ "1 oct", "2 oct", "2 oct 25%" }, 0),
        .noise = knob("NOISE", 0),
        .cutoff = .{ .name = "CUTOFF", .min = 10, .max = 20000, .initial = 220, .log = true },
        .resonance = knob("RESO", 35),
        .envelope = knob("VCF ENV", 38),
        .wobble = knob("VCF MOD", 0),
        .keys = knob("KEY", 40),
        .cv = .{ .name = "CV AMT", .min = -100, .initial = 50 },
        .vca = choice("VCA", &.{ "Env", "Gate" }, 0),
        .trigger = choice("TRIGGER", &.{ "Gate+Trig", "Gate", "LFO" }, 0),
        .attack = time("ATTACK", 15, 40000, 15),
        .decay = time("DECAY", 20, 100000, 4000),
        .sustain = knob("SUSTAIN", 30),
        .release = time("RELEASE", 20, 100000, 1500),
        .glide = .{ .name = "GLIDE MS", .max = 5000, .initial = 60 },
        .slide = choice("GLIDE", &.{ "Off", "Auto", "On" }, 0),
        .volume = knob("VOLUME", 80),
        .touch = knob("VELO", 0),
        .age = knob("AGE", 25),
        // What its lever does: sideways to pitch and filter, and pushed away.
        .bend = .{ .name = "BEND VCO", .max = 12, .initial = 2 },
        .open = knob("BEND VCF", 0),
        .shake = knob("MOD LFO", 30),
        // A key that is held down harder opens the filter, by four octaves at most.
        .press = knob("PRESS", 25),
    });
    break :blk all.values;
};

voice: Synth,
/// Where the lever is, and where it is heard to be.
lever: [2]f32 = @splat(0),
bent: f64 = 0,
/// How hard each key is held, and after those how hard all of them are, and what the
/// filter has followed of that.
weights: [129]f32 = @splat(0),
pressed: f64 = 0,
pushed: bool = false,

pub fn init(rate: f32, seed: u32) Self {
    return .{ .voice = .init(rate, seed) };
}
fn settings(m: *const Module, tempo: f64, push: f32) Synth.Params {
    const get = struct {
        fn raw(x: *const Module, id: Id) f64 {
            const i = @backingInt(id);
            return if (params[i].log) @exp2(x.smooth[i]) else x.smooth[i];
        }
        fn part(x: *const Module, id: Id) f64 {
            return raw(x, id) * 0.01;
        }
        fn pick(x: *const Module, comptime E: type, id: Id) E {
            return @fromBackingInt(@intCast(x.nearest(@backingInt(id))));
        }
    };
    const sync = m.nearest(@backingInt(Id.sync));
    return .{
        .rate = if (sync == 0) get.raw(m, .rate) * 0.01 else tempo / 60 / synth.lfo.divisions[@intCast(sync - 1)],
        .shape = get.pick(m, Synth.Shape, .wave),
        .vibrato = @min(1, get.part(m, .vibrato) + push * get.part(m, .shake)),
        .range = @intCast(m.nearest(@backingInt(Id.range))),
        .tune = get.raw(m, .tune) / 1200,
        .width = get.part(m, .width),
        .width_from = get.pick(m, Synth.Source, .width_from),
        .pulse = get.part(m, .pulse),
        .saw = get.part(m, .saw),
        .sub = get.part(m, .sub),
        .sub_shape = get.pick(m, Synth.Sub, .sub_shape),
        .noise = get.part(m, .noise),
        .cutoff = get.raw(m, .cutoff),
        .resonance = get.part(m, .resonance),
        .envelope = get.part(m, .envelope),
        .wobble = get.part(m, .wobble),
        .keys = get.part(m, .keys),
        .gated = m.nearest(@backingInt(Id.vca)) == 1,
        .trigger = get.pick(m, Synth.Trigger, .trigger),
        .attack = get.raw(m, .attack) * 1e-4,
        .decay = get.raw(m, .decay) * 1e-4,
        .sustain = get.part(m, .sustain),
        .release = get.raw(m, .release) * 1e-4,
        .glide = get.raw(m, .glide) * 1e-3,
        .slide = get.pick(m, Synth.Slide, .slide),
        .volume = get.part(m, .volume),
        .touch = get.part(m, .touch),
        .age = get.part(m, .age),
    };
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) {
        if (in.rewired) {
            x.voice.clear();
            x.pushed = x.lever[1] != 0;
            x.lever = @splat(0);
            x.weights = @splat(0);
        }
        for (in.notes[0..in.note_count]) |list| for (list.moves()) |*t| switch (t.number) {
            midi.bend => x.lever[0] = t.value,
            midi.modulation => {
                x.lever[1] = t.value;
                x.pushed = true;
            },
            midi.pressure => x.weights[if (t.pitch) |k| k else 128] = t.value,
            else => {},
        };
        const moved = m.follow(ctx.frames);
        const sync = m.nearest(@backingInt(Id.sync));
        if (moved or sync > 0 or x.pushed) x.voice.set(&settings(m, ctx.tempo, x.lever[1]));
        x.pushed = false;
        // In time with the song, its LFO is where the song is.
        if (sync > 0 and ctx.playing) x.voice.lfo.follow(@mod(ctx.position / (960 * @as(f64, synth.lfo.divisions[@intCast(sync - 1)])), 1));
    }
    const amount = m.smooth[@backingInt(Id.cv)] * 0.04;
    const octaves = m.smooth[@backingInt(Id.bend)] / 12;
    const wide = m.smooth[@backingInt(Id.open)] * 0.04;
    const heavy = m.smooth[@backingInt(Id.press)] * 0.04;
    var weight: f32 = 0;
    for (x.weights) |v| weight = @max(weight, v);
    const reach = 1 - @exp(-1 / (0.004 * m.rate));
    for (from..to) |i| {
        x.bent += (x.lever[0] - x.bent) * reach;
        x.pressed += (weight - x.pressed) * reach;
        // Releases come before attacks when several cables deliver on one frame.
        for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (n.frame != i or n.on != on or n.drum) continue;
            if (on) x.voice.on(n.pitch, @as(f64, @floatFromInt(n.velocity)) / 127) else {
                x.voice.off(n.pitch);
                x.weights[n.pitch] = 0;
            }
        };
        const y = x.voice.tick(std.math.clamp(in.cvAt(1, 0, i) + x.bent * octaves, -10, 10), std.math.clamp(in.cvAt(2, 0, i) * amount + x.bent * wide + x.pressed * heavy, -12, 12));
        // As loud as the other instruments.
        m.out[0].audio.data[0][i] = sig.both(2 * y);
        m.out[1].cv.data[0][i] = @floatCast(x.voice.envelope.voltage);
    }
}
