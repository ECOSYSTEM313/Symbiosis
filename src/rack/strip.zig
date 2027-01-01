//! The last stage of a track, return or group. All controls follow the same
//! automation and smoothing path whether the graph plays live or into a file.
const std = @import("std");
const Tap = @import("tap.zig");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const d = @import("fx").dsp;
const Pair = sig.Pair;
const both = sig.both;
const Strip = @This();
const Desk = @import("desk_eq.zig");
const studio = @import("fx").studio;
const heirloom = @import("fx").heirloom;
pub const Response = Desk.Response;
pub const Vintage = Desk.Vintage;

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
// The channel desk follows the existing cue controls. Cable endpoints, mix
// memories and controllers address the old settings by their original index.
pub const desk_start = 25;
pub const preamp = desk_start;
pub const drive = 26;
pub const iron = 27;
pub const eq_on = 28;
pub const eq_style = 29;
pub const hp = 30;
pub const lp = 31;
pub const eq_hz = [_]usize{ 32, 35, 38, 41 };
pub const eq_gain = [_]usize{ 33, 36, 39, 42 };
pub const eq_shape = [_]usize{ 34, 37, 40, 43 };
pub const dip = 44;
/// An old equalizer in place of the one of the desk. Songs without one do not name
/// these settings.
pub const vintage_start = 45;
pub const eq_model = vintage_start;
pub const eq_amp = 46;
pub const eq_drive = 47;
/// At its lower end the model finds the place itself.
pub const dip_hz = 48;
/// Additional send levels and tap switches follow the entire original desk.
/// A stored parameter index also addresses clips, CV and hardware mappings.
pub const extra_start = dip_hz + 1;
const original = 4;
const more = Module.sends - original;
const extra_taps = extra_start + more;

pub fn sendIndex(slot: usize) usize {
    std.debug.assert(slot < Module.sends);
    return if (slot < original) Module.first_send + slot else extra_start + slot - original;
}
pub fn tapIndex(slot: usize) usize {
    std.debug.assert(slot < Module.sends);
    return if (slot < original) pre + slot else extra_taps + slot - original;
}
pub fn sendSlot(index: usize) ?usize {
    if (index >= Module.first_send and index < Module.first_send + original) return index - Module.first_send;
    if (index >= extra_start and index < extra_taps) return original + index - extra_start;
    return null;
}
pub fn tapSlot(index: usize) ?usize {
    if (index >= pre and index < pre + original) return index - pre;
    if (index >= extra_taps and index < extra_taps + more) return original + index - extra_taps;
    return null;
}

const additional = blk: {
    @setEvalBranchQuota(20000);
    var knobs: [2 * more]d.Param = undefined;
    for (original..Module.sends) |k| {
        knobs[sendIndex(k) - extra_start] = d.knob(std.fmt.comptimePrint("SEND {c}", .{'A' + k}), 0);
        knobs[tapIndex(k) - extra_start] = tap(std.fmt.comptimePrint("TAP {c}", .{'A' + k}));
    }
    break :blk knobs;
};
const models = [_][]const u8{"Clean"} ++ studio.Circuit.names;
const shapes = [_][]const u8{ "Shelf", "Bell" };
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
} ++ [_]d.Param{
    d.choice("PREAMP", &models, 0),
    d.tenths("DRIVE DB", 0, 300, 0),
    d.choice("IRON", &studio.Iron.names, 0),
    d.toggle("EQ ON", true),
    d.choice("EQ STYLE", &.{ "Console", "Proportional", "Broad" }, 0),
    d.curved("HP HZ", 20, 500, 20),
    d.curved("LP HZ", 2000, 20000, 20000),
    d.curved("LOW HZ", 20, 500, 100),
    d.tenths("LOW DB", -150, 150, 0),
    d.choice("LOW SHAPE", &shapes, 0),
    d.curved("LOW MID HZ", 80, 3000, 400),
    d.tenths("LOW MID DB", -150, 150, 0),
    d.fine("LOW MID Q", 3, 60, 10),
    d.curved("HIGH MID HZ", 300, 10000, 2000),
    d.tenths("HIGH MID DB", -150, 150, 0),
    d.fine("HIGH MID Q", 3, 60, 10),
    d.curved("HIGH HZ", 1500, 20000, 10000),
    d.tenths("HIGH DB", -150, 150, 0),
    d.choice("HIGH SHAPE", &shapes, 0),
    d.tenths("DIP DB", 0, 150, 0),
    d.choice("EQ MODEL", heirloom.Model.labels("Desk", &heirloom.Model.names), 0),
    d.toggle("EQ AMP", true),
    d.tenths("EQ DRIVE DB", 0, 240, 0),
    d.curved("DIP HZ", 20, 7000, 20),
} ++ additional;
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
sends: [Module.sends][2]Module.Glide = @splat(@splat(.{})),
/// Output buffers start silent and are reused. A feedback loop may request
/// only one frame, so never clear a different part of the current block.
written: [Module.sends]Frames = @splat(.empty),
phones: [2]Module.Glide = @splat(.{}),
desk: Desk,
/// What comes out of it, for a window that looks at the sound.
seen: Tap = .{},

/// Keep the per-channel filter histories out of unrelated modules. Preparing
/// Glowworm's shared curves can start threads, so it happens at creation.
pub fn create(alloc: std.mem.Allocator) !*Strip {
    const s = try alloc.create(Strip);
    s.* = .{ .desk = Desk.init() };
    return s;
}

// The same operation order for settled and moving faders.
inline fn preFader(x: Pair, spread: f32, input: f32, balance: Pair) Pair {
    const mid = both((x[0] + x[1]) * 0.5);
    const stereo = if (spread == 1) x else mid + (x - mid) * both(spread);
    return stereo * both(input) * balance;
}

const Frames = std.StaticBitSet(sig.block);
const Send = struct {
    glide: *[2]Module.Glide,
    target: [2]f32,
    out: *[sig.block]Pair,
};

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
    const input_gain = d.linear(m.heard(trim) * 0.1);
    const active = s.desk.begin(m);
    const flip = m.heard(polarity);
    const wide = if (mono) 0 else m.heard(width) * 0.01;
    // Only audible and fading sends need per-frame processing. On the first
    // silent span prime the glides at zero so opening a send still fades in.
    var span: Frames = .empty;
    span.setRangeValue(.{ .start = from, .end = to }, true);
    var live: [Module.sends]Send = undefined;
    var count: usize = 0;
    var steady = true;
    for (&s.sends, &s.written, 0..) |*glide, *written, k| {
        const value = m.heard(sendIndex(k)) * 0.01;
        if (value == 0 and glide[0].value <= 0 and glide[1].value <= 0) {
            if (glide[0].value < 0) glide.* = @splat(.{ .value = 0 });
            if (!written.intersectWith(span).eql(.empty)) {
                @memset(m.out[1 + k].audio.data[0][from..to], both(0));
                written.* = written.differenceWith(span);
            }
            continue;
        }
        const target: [2]f32 = if (m.nearest(tapIndex(k)) != 0) .{ 0, value } else .{ value, 0 };
        if (glide[0].value != target[0] or glide[1].value != target[1]) steady = false;
        live[count] = .{ .glide = glide, .target = target, .out = &m.out[1 + k].audio.data[0] };
        written.setUnion(span);
        count += 1;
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
    // per-sample Glide.next calls until a control moves again.
    if (to - from > 1 and buses[0] == null and buses[1] == null and
        s.fader.value == gain and s.gate.value == on and s.spread.value == wide and
        s.input.value == input_gain and s.invert.value == flip and
        s.level[0].value == balance[0] and s.level[1].value == balance[1] and steady)
    {
        const input = input_gain * (1 - 2 * flip) * on;
        for (from..to) |i| {
            const x = in.sum(0, i);
            const before = preFader(if (active) s.desk.tick(x) else x, wide, input, balance);
            const after = before * both(gain);
            m.out[0].audio.data[0][i] = after;
            for (live[0..count]) |send| {
                send.out[i] = after * both(send.target[0]) + before * both(send.target[1]);
            }
        }
        return;
    }
    for (from..to) |i| {
        const x = in.sum(0, i);
        const w = s.spread.next(wide, rate);
        const a = s.input.next(input_gain, rate) * (1 - 2 * s.invert.next(flip, rate));
        const before = preFader(if (active) s.desk.tick(x) else x, w, a * s.gate.next(on, rate), .{ s.level[0].next(balance[0], rate), s.level[1].next(balance[1], rate) });
        const after = before * both(s.fader.next(gain, rate));
        m.out[0].audio.data[0][i] = after;
        for (live[0..count]) |send| {
            send.out[i] = after * both(send.glide[0].next(send.target[0], rate)) + before * both(send.glide[1].next(send.target[1], rate));
        }
        for (buses, 0..) |bus, k| if (bus) |b| {
            b[i] += Module.finite(before * both(s.phones[k].next(amounts[k], rate)));
        };
    }
}

test "mix desk keeps existing addresses and gives all sixteen returns their own controls and stereo jack" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    try std.testing.expectEqual(73, m.params.len);
    try std.testing.expectEqual(17, m.out.len);
    try std.testing.expectEqualStrings("Out", m.jackName(true, 0));
    try std.testing.expectEqualStrings("DIP HZ", params[48].name);
    for ("ABCDEFGHIJKLMNOP", 0..) |letter, k| {
        const level = sendIndex(k);
        const point = tapIndex(k);
        try std.testing.expectEqual(if (k < 4) k + 5 else k + 45, level);
        try std.testing.expectEqual(if (k < 4) k + 15 else k + 57, point);
        try std.testing.expectEqual(k, sendSlot(level).?);
        try std.testing.expectEqual(k, tapSlot(point).?);
        try std.testing.expectEqual(0, m.get(level));
        try std.testing.expectEqual(0, m.get(point));
        try std.testing.expect(m.moves(level) and m.moves(point));
        try std.testing.expectEqual(level, m.cvParam(m.cvInput(level).?).?);
        try std.testing.expect(m.cvInput(point) == null);
        try std.testing.expect(m.out[1 + k] == .audio);
        var buf: [8]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "Send {c}", .{letter}), m.jackName(true, 1 + k));
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "SEND {c}", .{letter}), params[level].name);
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "TAP {c}", .{letter}), params[point].name);
    }
    for (0..params.len + 1) |i| {
        if (i < 5 or (i >= 9 and i < 49) or i >= 61) try std.testing.expect(sendSlot(i) == null);
        if (i < 15 or (i >= 19 and i < 61) or i >= 73) try std.testing.expect(tapSlot(i) == null);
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
    for (0..Module.sends) |k| {
        m.set(sendIndex(k), @intCast(20 + k * 5));
        m.set(tapIndex(k), @intCast(k % 2));
    }
    var settled = m.state.channel.*;
    settled.process(m, &in, &ctx, 0, 1);
    // Start each change from a settled strip. A single frame always takes
    // the per-sample path, including both sides of a changing pre/post tap.
    const changes = [_][2]i32{
        .{ 0, 65 },                    .{ 0, 40 },                     .{ 1, 20 },                    .{ 2, 1 },   .{ trim, 0 },    .{ polarity, 0 },
        .{ width, 0 },                 .{ format, 1 },                 .{ Module.first_send + 3, 0 }, .{ pre, 1 }, .{ pre + 1, 0 }, .{ @intCast(sendIndex(15)), 0 },
        .{ @intCast(tapIndex(4)), 1 }, .{ @intCast(tapIndex(15)), 0 },
    };
    for (changes) |change| {
        const index: usize = @intCast(change[0]);
        const prior = m.get(index);
        m.set(index, change[1]);
        var span = settled;
        var scalar = settled;
        var result: [1 + Module.sends][sig.block]Pair = undefined;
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

test "mix desk fades silent sends in and out and clears only requested frames" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    const s = m.state.channel;
    const ctx = sig.Context{ .rate = 48000, .frames = sig.block, .position = 0, .increment = 0, .tempo = 120, .playing = true, .jump = false };
    var in: Module.Inputs = undefined;
    in.count[0] = 1;
    @memset(&in.values[0][0], both(1));
    const last = Module.sends - 1;
    const send = &m.out[1 + last].audio.data[0];
    s.process(m, &in, &ctx, 0, sig.block);
    m.set(sendIndex(last), 100);
    s.process(m, &in, &ctx, 0, sig.block);
    try std.testing.expect(send[0][0] > 0 and send[0][0] < send[sig.block - 1][0]);
    for (0..100) |_| s.process(m, &in, &ctx, 0, sig.block);
    try std.testing.expectApproxEqAbs(1, send[0][0], 0.00005);
    m.set(sendIndex(last), 0);
    // Preserve the last frame of the previous span while a shorter one fades.
    const end = sig.block - 1;
    const held = send[end];
    s.process(m, &in, &ctx, 0, end);
    try std.testing.expect(send[0][0] < 1 and send[0][0] > send[end - 1][0]);
    for (0..100) |_| s.process(m, &in, &ctx, 0, end);
    try std.testing.expectEqual(held, send[end]);
    try std.testing.expectEqual(1, s.written[last].count());
    s.process(m, &in, &ctx, end, sig.block);
    try std.testing.expectEqual(0, s.written[last].count());
    for (send) |x| try std.testing.expectEqual(both(0), x);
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
    const s = m.state.channel;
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

test "mix desk response follows the rendered low boost, separate dip, bell, shelves and cuts" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    try std.testing.expect(!m.state.channel.desk.begin(m));
    try std.testing.expectEqual(0, Response.of(m).db(500));
    m.set(eq_hz[0], 60);
    m.set(eq_gain[0], 90);
    const shelf = Response.of(m);
    m.set(dip, 40);
    const bass = Response.of(m);
    try std.testing.expect(bass.db(20) > 6);
    try std.testing.expectApproxEqAbs(shelf.db(135) - 4, bass.db(135), 0.01);
    m.set(hp, 37);
    m.set(lp, 12000);
    m.set(eq_gain[1], -60);
    m.set(eq_gain[2], 75);
    m.set(eq_gain[3], 50);
    m.set(eq_shape[1], 25);
    for (0..3) |style| {
        m.set(eq_style, @intCast(style));
        m.set(eq_shape[3], @intCast(style % 2));
        const graph = Response.of(m);
        // Whole cycles in the second half, after the filters have settled.
        for ([_]f32{ 60, 140, 400, 2000, 9600, 16000 }) |hz| {
            var desk = Desk.init();
            try std.testing.expect(desk.begin(m));
            var power: f64 = 0;
            for (0..9600) |i| {
                const phase = @as(f64, @floatFromInt(i)) * std.math.tau * hz / m.rate;
                const out = desk.tick(.{ @floatCast(@sin(phase)), 0 });
                if (i >= 4800) power += out[0] * out[0];
                try std.testing.expectEqual(0, out[1]);
            }
            try std.testing.expectApproxEqAbs(graph.db(hz), @as(f32, @floatCast(10 * @log10(power / 2400))), 0.025);
        }
    }
    m.set(eq_on, 0);
    try std.testing.expectEqual(0, Response.of(m).db(60));
}

test "mix desk old equalizers sound like their curve, and leave without a trace" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    m.set(eq_amp, 0);
    m.set(hp, 80);
    for (eq_gain, [_]i32{ 60, 40, 50, -40 }) |i, v| m.set(i, v);
    m.set(dip, 30);
    for (1..heirloom.Model.names.len + 1) |model| {
        m.set(eq_model, @intCast(model));
        const graph = Response.of(m);
        for ([_]f32{ 60, 400, 2000, 9600 }) |hz| {
            var desk = Desk.init();
            try std.testing.expect(desk.begin(m));
            var power: f64 = 0;
            for (0..14400) |i| {
                const phase = @as(f64, @floatFromInt(i)) * std.math.tau * hz / m.rate;
                const out = desk.tick(.{ @floatCast(@sin(phase)), 0 });
                if (i >= 9600) power += out[0] * out[0];
                try std.testing.expectEqual(0, out[1]);
            }
            try std.testing.expectApproxEqAbs(graph.db(hz), @as(f32, @floatCast(10 * @log10(power / 2400))), 0.05);
        }
    }
    // From the desk to a model and back, frame by frame as in one piece.
    var in: Module.Inputs = undefined;
    in.count[0] = 1;
    for (&in.values[0][0], 0..) |*x, i| x.* = .{ @as(f32, @floatFromInt(i)) / sig.block - 0.5, 0.3 };
    const ctx = sig.Context{ .rate = 48000, .frames = sig.block, .position = 0, .increment = 0, .tempo = 120, .playing = true, .jump = false };
    m.set(eq_amp, 1);
    m.set(eq_model, 0);
    var span = m.state.channel.*;
    span.process(m, &in, &ctx, 0, sig.block);
    var scalar = span;
    for (0..64) |step| {
        if (step == 2) m.set(eq_model, 6);
        if (step == 4) m.set(eq_model, 9);
        if (step == 6) m.set(eq_drive, 120);
        if (step == 24) m.set(eq_hz[1], 900);
        if (step == 26) m.set(eq_on, 0);
        span.process(m, &in, &ctx, 0, sig.block);
        const result = m.out[0].audio.data[0];
        for (0..sig.block) |i| scalar.process(m, &in, &ctx, i, i + 1);
        try std.testing.expectEqualSlices(Pair, &result, &m.out[0].audio.data[0]);
    }
    try std.testing.expectEqualSlices(Pair, &in.values[0][0], &m.out[0].audio.data[0]);
}

test "mix desk proportional gain narrows bells and broad makes them wider" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    m.set(eq_gain[1], 120);
    const base = Response.of(m);
    m.set(eq_style, 1);
    const pro = Response.of(m);
    m.set(eq_style, 2);
    const broad = Response.of(m);
    for ([_]Response{ base, pro, broad }) |curve| try std.testing.expectApproxEqAbs(12, curve.db(400), 0.01);
    try std.testing.expect(pro.db(800) < base.db(800));
    try std.testing.expect(broad.db(800) > base.db(800));
    m.set(eq_style, 1);
    m.set(eq_gain[1], 20);
    try std.testing.expect(Response.of(m).db(800) / 2 > pro.db(800) / 12);
}

test "mix desk Glowworm stages preserve channel separation, add color and return smoothly to clean" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    const shape = &m.state.channel.desk;
    m.set(drive, 240);
    try std.testing.expect(!shape.begin(m));
    var last: f32 = 0.25;
    for (1..models.len) |model| {
        m.set(preamp, @intCast(model));
        m.set(iron, @intCast(model % 3));
        try std.testing.expect(shape.begin(m));
        var error_sum: f64 = 0;
        for (0..1024) |i| {
            const x = if (i == 0 or i == 1023) 0.25 else @as(f32, @floatFromInt(i % 64)) / 32 - 1;
            const y = shape.tick(.{ x, 0 });
            if (i == 0) try std.testing.expectApproxEqAbs(last, y[0], 0.05);
            error_sum += @abs(y[0] - x);
            try std.testing.expect(@abs(y[0]) < 4);
            try std.testing.expectEqual(0, y[1]);
            last = y[0];
        }
        try std.testing.expect(error_sum > 10);
    }
    m.set(preamp, 0);
    m.set(iron, 0);
    try std.testing.expect(shape.begin(m));
    for (0..180) |_| _ = shape.tick(both(0.25));
    try std.testing.expect(!shape.begin(m));
    try std.testing.expectEqual(both(0.25), shape.tick(both(0.25)));
}

test "mix desk EQ and color reach both pre and post sends, with identical single frame playback" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    var in: Module.Inputs = undefined;
    in.count[0] = 1;
    for (&in.values[0][0], 0..) |*sample, i| sample.* = .{ @as(f32, @floatFromInt(i)) / sig.block, -0.6 };
    const ctx = sig.Context{ .rate = 48000, .frames = sig.block, .position = 0, .increment = 0, .tempo = 120, .playing = true, .jump = false };
    m.set(0, 50);
    m.set(Module.first_send, 100);
    m.set(pre, 1);
    m.set(Module.first_send + 1, 100);
    var span = m.state.channel.*;
    span.process(m, &in, &ctx, 0, sig.block);
    try std.testing.expectEqualSlices(Pair, &in.values[0][0], &m.out[1].audio.data[0]);
    var scalar = span;
    m.set(preamp, 3);
    m.set(drive, 120);
    m.set(iron, 1);
    m.set(eq_gain[1], 100);
    m.set(eq_shape[1], 20);
    m.set(hp, 130);
    for (0..16) |step| {
        if (step == 4) m.set(eq_hz[1], 600);
        if (step == 6) m.set(preamp, 4);
        if (step == 9) {
            m.set(eq_on, 0);
            m.set(preamp, 0);
            m.set(iron, 0);
        }
        span.process(m, &in, &ctx, 0, sig.block);
        const result = m.out[0].audio.data[0];
        const before = m.out[1].audio.data[0];
        try std.testing.expectEqualSlices(Pair, &result, &m.out[2].audio.data[0]);
        for (before, result) |x, y| try std.testing.expectEqual(x * both(0.5), y);
        for (0..sig.block) |i| scalar.process(m, &in, &ctx, i, i + 1);
        try std.testing.expectEqualSlices(Pair, &result, &m.out[0].audio.data[0]);
        if (step == 5) try std.testing.expect(!std.mem.eql(u8, std.mem.asBytes(&before), std.mem.asBytes(&in.values[0][0])));
    }
    try std.testing.expectEqualSlices(Pair, &in.values[0][0], &m.out[1].audio.data[0]);
}

test "mix desk rejects nonfinite inputs before preamp and EQ memory on settled and moving strips" {
    const m = try Module.create(std.testing.allocator, .channel, 1, 48000);
    defer m.release();
    const ctx = sig.Context{ .rate = 48000, .frames = sig.block, .position = 0, .increment = 0, .tempo = 120, .playing = true, .jump = false };
    var in: Module.Inputs = undefined;
    in.count[0] = 1;
    const source = &in.values[0][0];
    m.set(Module.first_send, 100);
    m.set(pre, 1);
    for ([_]bool{ false, true }) |color| {
        m.set(preamp, if (color) 1 else 0);
        m.set(iron, if (color) 2 else 0);
        m.set(eq_gain[0], if (color) 0 else 60);
        m.set(0, 100);
        @memset(source, Pair{ 2, -1.5 });
        var warmed = m.state.channel.*;
        warmed.process(m, &in, &ctx, 0, 1);
        if (!color) try std.testing.expect(m.out[0].audio.data[0][0][0] > 1);
        for ([_]i32{ 100, 50 }) |level| {
            m.set(0, level);
            var fault = warmed;
            var clean = warmed;
            source[3] = .{ std.math.nan(f32), 1 };
            source[9] = .{ 1, std.math.inf(f32) };
            source[15] = .{ -std.math.inf(f32), 1 };
            fault.process(m, &in, &ctx, 0, sig.block);
            const result = m.out[0].audio.data[0];
            const send = m.out[1].audio.data[0];
            for ([_]usize{ 3, 9, 15 }) |i| source[i] = both(0);
            clean.process(m, &in, &ctx, 0, sig.block);
            try std.testing.expectEqualSlices(Pair, &result, &m.out[0].audio.data[0]);
            try std.testing.expectEqualSlices(Pair, &send, &m.out[1].audio.data[0]);
            try std.testing.expect(@abs(result[sig.block - 1][0]) > 0.01);
        }
    }
}
