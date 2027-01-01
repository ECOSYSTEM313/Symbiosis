//! S5 live spectral instrument. The model and buffers are prepared at creation.
const std = @import("std");
pub const work = @import("cl1/workstation.zig");
const studio = @import("cl1/studio.zig");
const midi = @import("midi");
const s5 = @import("cl1/flagship.zig");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Room = @import("../cl1/room_send.zig").Room;
const Self = @This();
const names = [_][]const u8{ "Amber", "Cedar", "Alloy" };
const original = [_]Module.Param{
    .{ .name = "SCENE A", .max = 2, .initial = 0, .labels = &names },
    .{ .name = "SCENE B", .max = 2, .initial = 1, .labels = &names },
    .{ .name = "MORPH", .initial = 0 },
    .{ .name = "OPEN", .initial = 0 },
    .{ .name = "DRIVE", .initial = 0 },
    .{ .name = "BODY", .initial = 0 },
    .{ .name = "STRING", .initial = 0 },
    .{ .name = "LEVEL", .initial = 75 },
    .{ .name = "WAVE", .initial = 0 },
    .{ .name = "FM DEPTH", .initial = 0 },
    .{ .name = "WIDTH", .initial = 50 },
    .{ .name = "ROOM SEND", .initial = 0 },
};
pub const first = original.len + studio.specs.len;
pub const Pad = @import("cl1_pad.zig");
pub const pad_first = first + work.specs.len;
const base_params = original ++ blk: {
    var extra: [studio.specs.len + work.specs.len]Module.Param = undefined;
    for (&extra, studio.specs ++ work.specs) |*p, s| p.* = .{ .name = s.name, .initial = s.initial, .min = s.min, .max = s.max, .labels = s.labels };
    break :blk extra;
};
pub const stack = @import("cl1/stack.zig");
pub const stack_first = pad_first + Pad.params.len;
pub const tune_first = stack_first + stack.specs.len;
pub const voice_limit = tune_first + stack.tuning.len;
pub const capacity = @import("cl1/poly.zig").Rack.capacity;
pub const params = base_params ++ Pad.params ++ blk: {
    var controls: [stack.specs.len + stack.tuning.len]Module.Param = undefined;
    for (&controls, stack.specs ++ stack.tuning) |*p, s| p.* = .{ .name = s.name, .min = s.min, .max = s.max, .initial = s.initial, .labels = s.labels };
    break :blk controls;
} ++ [_]Module.Param{.{ .name = "VOICES", .min = 1, .max = capacity, .initial = capacity, .fixed = true }};
pad: Pad,
vintage: stack.Vintage,
rack_page: usize,
room: Room,
engine: s5.Engine,
last: [9 + studio.specs.len + work.specs.len]f32 = @splat(-1),
pub fn create(alloc: std.mem.Allocator, rate: f32) !*Self {
    const x = try alloc.create(Self);
    errdefer alloc.destroy(x);
    x.rack_page = 0;
    x.vintage = .{};
    x.pad = Pad.init(rate);
    x.room = Room.init(rate);
    x.last = @splat(-1);
    try x.engine.init(@embedFile("cl1/synth4.cl1m"), @intFromFloat(rate));
    x.engine.rack.host_lanes = true;
    return x;
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const e = &x.engine;
    if (from == 0) {
        if (in.rewired or ctx.jump) {
            e.rack.panic();
            e.fx.reset();
            x.room.reset();
            x.pad.clear();
            x.vintage = .{};
        }
        _ = m.follow(ctx.frames);
        e.rack.setLimit(@intCast(m.nearest(voice_limit)));
    }
    const dual = m.smooth[stack_first..][0..stack.specs.len];
    if (e.rack.setStack(@intFromFloat(dual[0]), @intCast(m.nearest(stack_first + 1)), dual[2], dual[3] * 0.01)) x.pad.clear();
    e.bank.patch.dual = dual.*;
    x.vintage.control(m.smooth[tune_first..][0..16], to - from, m.rate);
    const ratios = x.vintage.ratios;
    for (&e.rack.slots) |*slot| {
        const v = &slot.voice;
        if (v.fine_a != ratios[0] or v.fine_b != ratios[1]) {
            v.fine_a = ratios[0];
            v.fine_b = ratios[1];
            v.dirty = true;
        }
    }
    x.pad.tune = ratios[2..8].*;
    e.bank.patch.osc_tune = ratios[8..10].*;
    const current = m.smooth[0..7].* ++ m.smooth[8..10].* ++ m.smooth[original.len..pad_first].*;
    if (!std.mem.eql(f32, &current, &x.last)) {
        x.last = current;
        const a = s5.scenes[@intCast(std.math.clamp(m.nearest(0), 0, 2))];
        const b = s5.scenes[@intCast(std.math.clamp(m.nearest(1), 0, 2))];
        const v = current[9..][0..studio.specs.len];
        const scene = studio.blend(a, b, current[2] * 0.01, v);
        studio.apply(e, scene, .{ current[3] * 0.01, current[4] * 0.01, current[5] * 0.01, current[6] * 0.01 }, current[7] * 0.01, current[8], v);
        work.apply(e, current[9 + studio.specs.len ..]);
    }
    var l: [sig.block]f32 = undefined;
    var r: [sig.block]f32 = undefined;
    const lists = in.notes[0..in.note_count];
    var at = from;
    while (at < to) {
        var end = to;
        for ([_]bool{ false, true }) |on| for (lists) |ns| for (ns.slice()) |n| {
            if (n.drum or n.on != on) continue;
            if (n.frame > at) end = @min(end, n.frame);
            if (n.frame == at) e.rack.hostNote(n.lane, n.member.id, n.pitch, if (on) @as(f32, @floatFromInt(n.velocity)) / 127 else 0);
        };
        for (lists) |ns| for (ns.moves()) |t| {
            if (t.frame > at) end = @min(end, t.frame);
            if (t.frame != at) continue;
            switch (t.number) {
                midi.bend => e.rack.express(t.lane, t.member.id, t.pitch, .bend, t.value * @as(f32, if (t.member.id == 0) 2 else @floatFromInt(t.member.range))),
                midi.pressure => e.rack.express(t.lane, t.member.id, t.pitch, .pressure, t.value),
                73, 74 => e.rack.express(t.lane, t.member.id, t.pitch, .slide, t.value * 2 - 1),
                midi.pedal => if (t.member.id == 0) {
                    e.rack.midi(0xb0, 64, if (t.value >= 0.5) 127 else 0);
                },
                else => {},
            }
        };
        e.render(l[at..end], r[at..end], ctx.tempo);
        x.pad.render(m.smooth[pad_first..stack_first], &e.rack, l[at..end], r[at..end], ctx.tempo);
        for (at..end) |i| {
            var pair = x.room.tick(.{ l[i], r[i] }, m.smooth[11] * 0.01);
            if (m.smooth[10] != 50) {
                const side = (pair[0] - pair[1]) * 0.01 * (m.smooth[10] - 50);
                pair += sig.Pair{ side, -side };
            }
            pair = .{ x.vintage.tick(pair[0], 0), x.vintage.tick(pair[1], 1) };
            m.out[0].audio.data[0][i] = pair * sig.both(m.smooth[7] * 0.01);
        }
        at = end;
    }
}
test "CL1 S5 preserves note offset and produces stereo through the rack" {
    const m = try Module.create(std.testing.allocator, .cl1_morph, 42, 48000);
    defer m.release();
    var in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    _ = notes.push(.{ .frame = 21, .lane = 0, .drum = false, .on = true, .pitch = 57, .velocity = 112 });
    var width: f32 = 0;
    for (0..60) |b| {
        m.process(&in, &ctx, 0, sig.block);
        notes.clear();
        for (m.out[0].audio.data[0], 0..) |p, i| {
            if (b == 0 and i < 21) try std.testing.expectEqual(sig.both(0), p);
            width += @abs(p[0] - p[1]);
        }
    }
    try std.testing.expect(width > 0.01);
}

/// The UI only reads atomic parameter targets and the immutable cache.
pub fn source(m: *const Module) [2]@import("cl1/morph.zig").Spectrum {
    var v: studio.Values = undefined;
    for (&v, 0..) |*to, i| to.* = @floatFromInt(m.get(original.len + i));
    var controls: work.Values = undefined;
    for (&controls, 0..) |*to, i| to.* = @floatFromInt(m.get(first + i));
    const a = s5.scenes[@intCast(m.get(0))];
    const b = s5.scenes[@intCast(m.get(1))];
    const base = studio.blend(a, b, @as(f32, @floatFromInt(m.get(2))) * 0.01, &v);
    const scene = studio.resolve(base, @as(f32, @floatFromInt(m.get(8))) * 0.01, &v);
    return work.spectra(&m.state.cl1_morph.engine.cache, scene, &v, @floatFromInt(m.get(9)), &controls);
}
