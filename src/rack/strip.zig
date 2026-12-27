//! The last stage of a track, return or group. All controls follow the same
//! automation and smoothing path whether the graph plays live or into a file.
const std = @import("std");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const d = @import("fx").dsp;
const Pair = sig.Pair;
const both = sig.both;
const Strip = @This();

// Keep the original addresses through SEND D for existing clips and controllers.
pub const trim = 9;
pub const polarity = 10;
pub const width = 11;
pub const format = 12;
pub const offset = 13;
pub const safe = 14;
pub const pre = 15;
pub const vca = 19;
pub const cue = 23;
pub const params = [_]d.Param{
    d.range("LEVEL", 0, 125, 100),                                                                d.range("PAN", -100, 100, 0),
    toggle("MUTE"),                                                                               toggle("SOLO"),
    .{ .name = "CUT", .max = 1, .initial = 0, .hidden = true },                                   d.knob("SEND A", 0),
    d.knob("SEND B", 0),                                                                          d.knob("SEND C", 0),
    d.knob("SEND D", 0),                                                                          d.tenths("TRIM DB", -360, 240, 0),
    d.choice("POLARITY", &.{ "Normal", "Invert" }, 0),                                            d.range("WIDTH", 0, 200, 100),
    d.choice("SOURCE", &.{ "Stereo", "Mono" }, 0),                                                d.tenths("OFFSET DB", -600, 120, 0),
    .{ .name = "SOLO SAFE", .max = 1, .initial = 0, .labels = &.{ "Off", "On" }, .fixed = true }, tap("TAP A"),
    tap("TAP B"),                                                                                 tap("TAP C"),
    tap("TAP D"),                                                                                 toggle("VCA 1"),
    toggle("VCA 2"),                                                                              toggle("VCA 3"),
    toggle("VCA 4"),                                                                              d.knob("CUE 1", 0),
    d.knob("CUE 2", 0),
};
pub const output_trim = 5;
pub const master = [_]d.Param{
    d.knob("LEVEL", 80),
    d.tenths("VCA 1 DB", -600, 120, 0),
    d.tenths("VCA 2 DB", -600, 120, 0),
    d.tenths("VCA 3 DB", -600, 120, 0),
    d.tenths("VCA 4 DB", -600, 120, 0),
    d.tenths("MASTER DB", -360, 120, 0),
};
fn toggle(name: []const u8) d.Param {
    return d.choice(name, &.{ "Off", "On" }, 0);
}
fn tap(name: []const u8) d.Param {
    return d.choice(name, &.{ "Post", "Pre" }, 0);
}

fader: Module.Glide = .{},
level: [2]Module.Glide = @splat(.{}),
input: Module.Glide = .{},
invert: Module.Glide = .{},
spread: Module.Glide = .{},
gate: Module.Glide = .{},
sends: [4][2]Module.Glide = @splat(@splat(.{})),
phones: [2]Module.Glide = @splat(.{}),

pub fn process(s: *Strip, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const rate = m.rate;
    const on: f32 = if (m.nearest(2) + m.nearest(4) > 0) 0 else 1;
    const mono = m.nearest(format) != 0;
    const pan = m.heard(1) * 0.01;
    const theta = (pan + 1) * std.math.pi / 4;
    const balance = if (mono) Pair{ @cos(theta), @sin(theta) } else Pair{ @min(1, 1 - pan), @min(1, 1 + pan) };
    var db = m.heard(offset);
    for (ctx.vca, 0..) |v, k| if (m.nearest(vca + k) != 0) {
        db += v;
    };
    const gain = m.heard(0) * 0.01 * d.linear(db * 0.1);
    const drive = d.linear(m.heard(trim) * 0.1);
    const flip = m.heard(polarity);
    const wide = if (mono) 0 else m.heard(width) * 0.01;
    var levels: [4][2]f32 = undefined;
    for (&levels, 0..) |*send, k| {
        const value = m.heard(Module.first_send + k) * 0.01;
        send.* = if (m.nearest(pre + k) != 0) .{ 0, value } else .{ value, 0 };
    }
    var buses: [2]?[]Pair = @splat(null);
    var amounts: [2]f32 = @splat(0);
    if (ctx.sides) |sides| for (ctx.cues, 0..) |pair, k| {
        amounts[k] = m.heard(cue + k) * 0.01;
        if (amounts[k] == 0 and s.phones[k].value <= 0) continue;
        if (sides.at + to > sides.frames) continue;
        if (sides.of(pair)) |bus| buses[k] = bus[sides.at..];
    };
    for (from..to) |i| {
        const x = in.sum(0, i);
        const mid = both((x[0] + x[1]) * 0.5);
        const w = s.spread.next(wide, rate);
        const stereo = if (w == 1) x else mid + (x - mid) * both(w);
        const a = s.input.next(drive, rate) * (1 - 2 * s.invert.next(flip, rate));
        const before = stereo * both(a * s.gate.next(on, rate)) * Pair{ s.level[0].next(balance[0], rate), s.level[1].next(balance[1], rate) };
        const after = before * both(s.fader.next(gain, rate));
        m.out[0].audio.data[0][i] = after;
        for (&s.sends, levels, 0..) |*send, value, k| {
            m.out[1 + k].audio.data[0][i] = after * both(send[0].next(value[0], rate)) + before * both(send[1].next(value[1], rate));
        }
        for (buses, 0..) |bus, k| if (bus) |b| {
            b[i] += Module.finite(before * both(s.phones[k].next(amounts[k], rate)));
        };
    }
}
