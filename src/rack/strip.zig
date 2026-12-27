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

// The same operation order for settled and moving faders.
inline fn preFader(x: Pair, spread: f32, input: f32, balance: Pair) Pair {
    const mid = both((x[0] + x[1]) * 0.5);
    const stereo = if (spread == 1) x else mid + (x - mid) * both(spread);
    return stereo * both(input) * balance;
}

fn sendsSettled(s: *const Strip, levels: [4][2]f32) bool {
    for (s.sends, levels) |send, target| {
        if (send[0].value != target[0] or send[1].value != target[1]) return false;
    }
    return true;
}

pub fn process(s: *Strip, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const rate = m.rate;
    // Use the channel's normal smoothing without touching stored mutes,
    // automation, solos or the master level.
    const on: f32 = if (ctx.backup != 0) @floatFromInt(@intFromBool(ctx.backup == m.id)) else if (m.nearest(2) + m.nearest(4) > 0) 0 else 1;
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
    // A span has constant targets. Once all glides have reached them, skip
    // fifteen per-sample Glide.next calls until a control moves again.
    if (to - from > 1 and buses[0] == null and buses[1] == null and
        s.fader.value == gain and s.gate.value == on and s.spread.value == wide and
        s.input.value == drive and s.invert.value == flip and
        s.level[0].value == balance[0] and s.level[1].value == balance[1] and s.sendsSettled(levels))
    {
        const input = drive * (1 - 2 * flip) * on;
        for (from..to) |i| {
            const before = preFader(in.sum(0, i), wide, input, balance);
            const after = before * both(gain);
            m.out[0].audio.data[0][i] = after;
            inline for (0..4) |k| {
                m.out[1 + k].audio.data[0][i] = after * both(levels[k][0]) + before * both(levels[k][1]);
            }
        }
        return;
    }
    for (from..to) |i| {
        const x = in.sum(0, i);
        const w = s.spread.next(wide, rate);
        const a = s.input.next(drive, rate) * (1 - 2 * s.invert.next(flip, rate));
        const before = preFader(x, w, a * s.gate.next(on, rate), .{ s.level[0].next(balance[0], rate), s.level[1].next(balance[1], rate) });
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

test "mix desk settled spans and control changes match single-frame processing" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    var in: Module.Inputs = undefined;
    in.count[0] = 2;
    for (0..sig.block) |i| {
        const x = @as(f32, @floatFromInt(i)) / sig.block;
        in.values[0][0][i] = .{ x, -x };
        in.values[0][1][i] = .{ x * 0.6, x - 0.5 };
    }
    const ctx = sig.Context{ .rate = 48000, .frames = sig.block, .position = 0, .increment = 0, .tempo = 120, .playing = true, .jump = false };
    m.set(0, 65);
    m.set(1, -33);
    m.set(trim, -17);
    m.set(polarity, 1);
    m.set(width, 127);
    for (0..4) |k| {
        m.set(Module.first_send + k, @intCast(20 + k * 13));
        m.set(pre + k, @intCast(k % 2));
    }
    var settled = Strip{};
    settled.process(m, &in, &ctx, 0, 1);
    // Start each change from a settled strip. A single frame always takes
    // the per-sample path, including both sides of a changing pre/post tap.
    const changes = [_][2]i32{
        .{ 0, 65 },    .{ 0, 40 },     .{ 1, 20 },                    .{ 2, 1 },   .{ trim, 0 },    .{ polarity, 0 },
        .{ width, 0 }, .{ format, 1 }, .{ Module.first_send + 3, 0 }, .{ pre, 1 }, .{ pre + 1, 0 },
    };
    for (changes) |change| {
        const index: usize = @intCast(change[0]);
        const prior = m.get(index);
        m.set(index, change[1]);
        var span = settled;
        var scalar = settled;
        var result: [5][sig.block]Pair = undefined;
        for (m.out) |*out| @memset(&out.audio.data[0], both(-9));
        span.process(m, &in, &ctx, 3, 62);
        for (m.out, &result) |*out, *frames| {
            frames.* = out.audio.data[0];
            @memset(&out.audio.data[0], both(-9));
        }
        for (3..62) |i| scalar.process(m, &in, &ctx, i, i + 1);
        for (m.out, &result) |*out, *frames| {
            try std.testing.expectEqualSlices(u8, std.mem.asBytes(&out.audio.data[0]), std.mem.asBytes(frames));
        }
        try std.testing.expectEqualDeep(scalar, span);
        m.set(index, prior);
    }
}

test "mix desk cue starts and fades on an otherwise settled strip" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    m.set(0, 0);
    var in: Module.Inputs = undefined;
    in.count[0] = 1;
    @memset(&in.values[0][0], both(0.5));
    const sides = try std.testing.allocator.create(sig.Sides);
    defer std.testing.allocator.destroy(sides);
    sides.* = .{ .count = 2 };
    sides.begin(sig.block);
    const ctx = sig.Context{
        .rate = 48000,
        .frames = sig.block,
        .position = 0,
        .increment = 0,
        .tempo = 120,
        .playing = true,
        .jump = false,
        .sides = sides,
        .cues = .{ 1, 255 },
    };
    const s = &m.state.channel;
    s.process(m, &in, &ctx, 0, 1);
    m.set(cue, 100);
    s.process(m, &in, &ctx, 1, 16);
    try std.testing.expectEqual(0, m.out[0].audio.data[0][1][0]);
    try std.testing.expectEqual(0.5, sides.data[1][1][0]);
    m.set(cue, 0);
    s.process(m, &in, &ctx, 16, sig.block);
    try std.testing.expect(sides.data[1][16][0] < 0.5);
    try std.testing.expect(sides.data[1][sig.block - 1][0] > 0);
}
