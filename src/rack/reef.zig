//! Coral Reef as a module: an instrument with a voice for every key. It takes
//! the notes itself, so nothing stands between them that could run out.
const std = @import("std");
const analog = @import("analog");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Divider = analog.Divider;
const Param = Module.Param;
const Self = @This();

const Id = enum { wave, width, pwm, octave, temper, drift, cutoff, resonance, envelope, keys, attack, decay, sustain, release, touch, rate, vibrato, bend, peaks, peak, sweep, spread, level, voices };
fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
fn range(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}
pub const params = blk: {
    const all = std.enums.EnumArray(Id, Param).init(.{
        .wave = choice("WAVE", &.{ "Saw", "Square", "Pulse", "Triangle" }, 0),
        .width = range("WIDTH", 5, 95, 30),
        .pwm = knob("PWM", 25),
        .octave = range("OCTAVE", -2, 2, 0),
        .temper = choice("TEMPER", &.{ "Equal", "Just", "Pythag.", "Meantone", "Werck." }, 0),
        .drift = knob("DRIFT", 25),
        .cutoff = curved("CUTOFF", 20, 20000, 1100),
        .resonance = knob("RESO", 25),
        .envelope = range("ENV AMT", -100, 100, 40),
        .keys = knob("KEY", 60),
        .attack = curved("ATTACK", 1, 20000, 8),
        .decay = curved("DECAY", 1, 20000, 1500),
        .sustain = knob("SUSTAIN", 60),
        .release = curved("RELEASE", 1, 20000, 600),
        .touch = knob("VELO", 40),
        .rate = .{ .name = "LFO HZ", .min = 5, .max = 2000, .initial = 520, .log = true, .digits = 2 },
        .vibrato = knob("VIBRATO", 4),
        .bend = range("BEND", 0, 24, 2),
        .peaks = knob("PEAKS", 0),
        .peak = curved("PEAK HZ", 50, 5000, 450),
        .sweep = knob("SWEEP", 30),
        .spread = knob("SPREAD", 60),
        .level = range("LEVEL", 0, 200, 100),
        .voices = Module.key_limit,
    });
    break :blk all.values;
};

voice: Divider,
/// How hard each key is held, and how hard all of them are.
weights: [128]f32 = @splat(0),
weight: f32 = 0,
/// The wheels, and where the one for the pitch is heard to be.
lever: [2]f32 = @splat(0),
bent: f32 = 0,

pub fn init(rate: f32, seed: u32) Self {
    return .{ .voice = .init(rate, seed) };
}
fn settings(m: *const Module) Divider.Setup {
    const get = struct {
        fn raw(x: *const Module, id: Id) f32 {
            const i = @backingInt(id);
            return if (params[i].log) @exp2(x.smooth[i]) else x.smooth[i];
        }
        fn part(x: *const Module, id: Id) f32 {
            return raw(x, id) * 0.01;
        }
        fn pick(x: *const Module, id: Id) i32 {
            return x.nearest(@backingInt(id));
        }
    };
    return .{
        .wave = @fromBackingInt(@intCast(get.pick(m, .wave))),
        .width = get.part(m, .width),
        .pwm = get.part(m, .pwm),
        .octave = get.pick(m, .octave),
        .temper = @fromBackingInt(@intCast(get.pick(m, .temper))),
        .drift = get.part(m, .drift),
        .cutoff = get.raw(m, .cutoff),
        .resonance = get.part(m, .resonance),
        .envelope = get.part(m, .envelope),
        .follow = get.part(m, .keys),
        .attack = get.raw(m, .attack) / 1000,
        .decay = get.raw(m, .decay) / 1000,
        .sustain = get.part(m, .sustain),
        .release = get.raw(m, .release) / 1000,
        .velocity = get.part(m, .touch),
        .rate = get.raw(m, .rate) / 100,
        .vibrato = get.raw(m, .vibrato),
        .peaks = get.part(m, .peaks),
        .peak = get.raw(m, .peak),
        .sweep = get.part(m, .sweep),
        .spread = get.part(m, .spread),
        .level = get.part(m, .level),
    };
}
/// The wheels, and how hard a key that is held is pressed.
fn turn(x: *Self, t: *const sig.Turn) void {
    switch (t.number) {
        midi.bend => x.lever[0] = t.value,
        midi.modulation => x.lever[1] = t.value,
        midi.pressure => {
            if (t.pitch) |key| x.weights[key] = t.value else x.weight = t.value;
            for (&x.voice.press, &x.weights, x.voice.fingers) |*p, own, held| {
                if (held > 0) p.* = @max(own, x.weight);
            }
        },
        else => {},
    }
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) {
        if (in.rewired) {
            x.voice.clear();
            x.lever = @splat(0);
            x.weights = @splat(0);
            x.weight = 0;
        }
        _ = m.follow(ctx.frames);
        x.voice.setKeyLimit(@intCast(m.nearest(@backingInt(Id.voices))));
    }
    var setup = settings(m);
    setup.song = ctx.tuning.off[60..72].*;
    const octaves = m.smooth[@backingInt(Id.bend)] / 12;
    const out = &m.out[0].audio.data[0];
    // From one moment at which something happens to the next.
    var at = from;
    while (at < to) {
        var end = to;
        for (in.notes[0..in.note_count]) |list| for (list.moves()) |*t| {
            if (t.frame == at) x.turn(t) else if (t.frame > at) end = @min(end, t.frame);
        };
        // Releases come before attacks when several cables deliver on one frame.
        for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (n.drum) continue;
            if (n.frame > at) end = @min(end, n.frame);
            if (n.frame != at or n.on != on or on and !ctx.tuning.plays(n.pitch)) continue;
            if (on) {
                x.voice.down(n.pitch, @as(f32, @floatFromInt(n.velocity)) / 127);
                x.voice.press[n.pitch] = @max(x.weights[n.pitch], x.weight);
            } else {
                x.voice.up(n.pitch);
                if (x.voice.fingers[n.pitch] == 0) x.weights[n.pitch] = 0;
            }
        };
        const long: f32 = @floatFromInt(end - at);
        x.bent += (x.lever[0] - x.bent) * (1 - @exp(-long / (0.004 * m.rate)));
        setup.bend = x.bent * octaves;
        setup.wheel = x.lever[1];
        setup.open = std.math.clamp(in.cvAt(1, 0, at), -2, 2) * 4;
        x.voice.render(&setup, out[at..end]);
        at = end;
    }
}
