//! Native note and modulation adapter for the two FM-1 source targets.
//! Each device owns its voice memory. No code or patches are loaded at run time.
const std = @import("std");
const Wide = @import("wide").Value;
const Module = @import("module.zig");
const sig = @import("signal.zig");
const imported = @import("../fm1/felucca/engines.zig");
const Self = @This();

const State = extern struct { words: [1024]u64 };
extern fn sym_fm1_init(*State, c_uint) void;
extern fn sym_fm1_voices(*State, c_uint) void;
extern fn sym_guest_voices(*State, c_uint) void;
extern fn sym_fm1_set(*State, c_uint, c_uint) void;
extern fn sym_fm1_note(*State, c_uint, c_uint) void;
extern fn sym_fm1_render(*State, [*]i16, c_uint) void;
extern fn sym_guest_init(*State, c_uint, c_uint) void;
extern fn sym_guest_set(*State, c_uint, c_uint) void;
extern fn sym_guest_note(*State, c_uint, c_uint) void;
extern fn sym_guest_render(*State, [*]i16, c_uint) void;

pub const pocket = imported.Engine{
    .id = "pocket",
    .name = "Pulsar 8",
    .labels = .{ "Cutoff", "Reso", "Env Mod", "Decay", "Accent", "Wave", "Drive", "Slide" },
    .defaults = .{ 64, 64, 64, 64, 64, 0, 0, 21 },
};
pub const models = [_]imported.Engine{pocket} ++ imported.all;
pub const kinds = blk: {
    var a: [models.len]Module.Kind = undefined;
    for (models, 0..) |model, i| a[i] = @field(Module.Kind, "fm1_" ++ model.id);
    break :blk a;
};
pub fn about(comptime i: usize) Module.Descriptor {
    const model = models[i];
    var list: [9]Module.Param = undefined;
    for (list[0..8], model.labels, model.defaults) |*p, name, v| p.* = .{ .name = name, .initial = v, .max = 127 };
    list[8] = .{ .name = "VOICES", .min = 1, .max = 8, .initial = if (i == 0) 1 else 8, .fixed = true };
    const params = list;
    return .{
        .name = model.name,
        .what = if (i == 0) "FM-1 acid bass" else "FM-1 synth",
        .words = "fm1 m-vave pocket hardware " ++ (if (i == 0) "portable bass acid slide" else "felucca"),
        .in = &.{.{ .name = "Notes", .type = .notes }},
        .out = &.{.{ .name = "Out", .type = .audio }},
        .params = &params,
    };
}

memory: State = undefined,
model: u8,
rate: c_uint,
voices: u8 = 0,
/// Audio publishes note changes. The editor never reads the realtime key counters.
lights: [2]Wide(u64) = @splat(.init(0)),
held: [128]u8 = @splat(0),
last: [8]u8 = @splat(255),

pub fn init(x: *Self, kind: Module.Kind, rate: f32) void {
    x.* = .{ .model = @intCast(std.mem.findScalar(Module.Kind, &kinds, kind).?), .rate = @intFromFloat(@round(rate)) };
    x.reset();
}
fn reset(x: *Self) void {
    if (x.model == 0) sym_fm1_init(&x.memory, x.rate) else sym_guest_init(&x.memory, x.rate, x.model - 1);
    x.held = @splat(0);
    for (&x.lights) |*bits| bits.store(0, .monotonic);
    x.voices = 0;
    x.last = @splat(255);
}
fn note(x: *Self, n: sig.Note) void {
    const count = &x.held[n.pitch];
    if (n.on) {
        count.* +|= 1;
    } else {
        if (count.* == 0) return;
        count.* -= 1;
        if (count.* > 0) return;
    }
    const bits = &x.lights[n.pitch / 64];
    const mask = @as(u64, 1) << @truncate(n.pitch);
    const old = bits.load(.monotonic);
    bits.store(if (n.on) old | mask else old & ~mask, .monotonic);
    const v: c_uint = if (n.on) @max(1, n.velocity) else 0;
    if (x.model == 0) sym_fm1_note(&x.memory, n.pitch, v) else sym_guest_note(&x.memory, n.pitch, v);
}

pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    if (from == 0 and in.rewired) x.reset();
    const voices: u8 = @intCast(m.nearest(8));
    if (x.voices != voices) {
        if (x.model == 0) sym_fm1_voices(&x.memory, voices) else sym_guest_voices(&x.memory, voices);
        x.voices = voices;
    }
    for (&x.last, 0..) |*old, i| {
        const v: u8 = @intCast(m.nearest(i));
        if (v == old.*) continue;
        old.* = v;
        if (x.model == 0) sym_fm1_set(&x.memory, @intCast(i), v) else sym_guest_set(&x.memory, @intCast(i), v);
    }
    const out = &m.out[0].audio.data[0];
    var at = from;
    var samples: [sig.block * 2]i16 = undefined;
    while (at < to) {
        var end = to;
        for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (n.drum) continue;
            if (n.frame > at) end = @min(end, n.frame);
            if (n.frame == at and n.on == on) x.note(n);
        };
        const frames: c_uint = @intCast(end - at);
        if (x.model == 0) sym_fm1_render(&x.memory, &samples, frames) else sym_guest_render(&x.memory, &samples, frames);
        for (out[at..end], 0..) |*pair, i| {
            const raw: sig.Pair = .{ @floatFromInt(samples[i * 2]), @floatFromInt(samples[i * 2 + 1]) };
            pair.* = raw * sig.both(1.0 / 32768.0);
        }
        at = end;
    }
}

test "FM-1 source instruments play sample-offset events, release and reset with the same eight patch knobs" {
    const t = std.testing;
    const ctx = sig.Context{ .rate = 44100, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    for (kinds) |kind| {
        errdefer std.debug.print("Engine {t}\n", .{kind});
        const m = try Module.create(t.allocator, kind, 1, 44100);
        defer m.release();
        var list: sig.Notes = .{};
        var in = Module.Inputs{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        in.notes[0] = &list;
        try t.expectEqual(9, m.params.len);
        try t.expect(list.push(.{ .pitch = 54, .on = true, .frame = 19, .lane = 0, .velocity = 100, .drum = false }));
        var peak: f32 = 0;
        for (0..50) |k| {
            m.process(&in, &ctx, 0, sig.block);
            list.clear();
            for (m.out[0].audio.data[0], 0..) |pair, j| {
                if (k == 0 and j < 19) try t.expect(@abs(pair[0]) < 0.001);
                peak = @max(peak, @abs(pair[0]));
            }
        }
        try t.expect(peak > 0.001 and peak <= 1);
        try t.expect(list.push(.{ .pitch = 54, .on = false, .frame = 15, .lane = 0, .velocity = 0, .drum = false }));
        for (0..sig.block) |k| m.process(&in, &ctx, k, k + 1);
        try t.expectEqual(0, m.state.pocket.held[54]);
        list.clear();
        in.rewired = true;
        m.process(&in, &ctx, 0, sig.block);
        for (m.out[0].audio.data[0]) |pair| try t.expect(@abs(pair[0]) < 0.001);
    }
}
