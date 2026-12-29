//! What the devices with samples do with a finger that presses, and with one note of an
//! MPE keyboard that is bent.
const std = @import("std");
const Module = @import("module.zig");
const Session = @import("../app/session.zig");
const sig = @import("signal.zig");
const midi = @import("midi");
const drums = @import("drums");
const synth = @import("synth");
const alloc = std.testing.allocator;
const expect = std.testing.expect;

/// Plays one note for a second with a turn behind it, and tells how loud the second half
/// was and how often it went up through zero there.
/// The grains meet by chance, so four times say more than one.
fn play(m: *Module, note: sig.Note, turn: ?sig.Turn) [2]f32 {
    var mean: @Vector(2, f32) = @splat(0);
    _ = once(m, note, null);
    for (0..4) |_| mean += once(m, note, turn);
    return mean / @as(@Vector(2, f32), @splat(4));
}
fn once(m: *Module, note: sig.Note, turn: ?sig.Turn) [2]f32 {
    const in = alloc.create(Module.Inputs) catch unreachable;
    defer alloc.destroy(in);
    in.count = @splat(0);
    in.voices = 1;
    in.part_count = 0;
    in.asleep = 0;
    in.pads = &@splat(null);
    var list = sig.Notes{};
    in.notes[0] = &list;
    in.note_count = 1;
    var sum: f32 = 0;
    var ups: f32 = 0;
    var was: f32 = 0;
    for (0..750) |k| {
        in.rewired = k == 0;
        list = .{};
        if (k == 1) _ = list.push(note);
        if (k == 2) if (turn) |t| {
            _ = list.turn(t);
        };
        m.process(in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 }, 0, 64);
        if (k >= 375) for (m.out[0].audio.data[0]) |x| {
            sum += x[0] * x[0];
            ups += @floatFromInt(@intFromBool(was <= 0 and x[0] > 0));
            was = x[0];
        };
    }
    return .{ @sqrt(sum / 24000), ups * 2 };
}
fn tone(buf: []f32) []f32 {
    for (buf, 0..) |*v, i| v.* = 0.4 * @sin(std.math.tau * 261.6256 * @as(f32, @floatFromInt(i)) / 48000);
    return buf;
}
test "Grain and the sampler feel how hard a key is held and bend the note of one finger" {
    var buf: [96000]f32 = undefined;
    const x = tone(&buf);
    const member = midi.Mpe.Member{ .id = 7, .channel = 3, .range = 48 };
    for ([_]Module.Kind{ .grain, .wolf16 }) |kind| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        if (kind == .grain) {
            try Session.setClip(m, try synth.Clip.init(alloc, "Tone", 48000, x));
            for ([_][]const u8{ "DRIVE", "REVERB", "SPRAY", "SCAN", "REVERSE", "WIDTH", "Scatter", "Delay" }) |name| try expect(m.setNamed(name, 0));
            try expect(m.setNamed("SIZE", 90) and m.setNamed("DENSITY", 80));
        } else {
            Session.setSample(m, try drums.Wolf16.Own.init(alloc, "Tone", 48000, x));
            try expect(m.setNamed("MODEL", 1));
        }
        try expect(m.setNamed("TOUCH", 100));
        const note = sig.Note{ .frame = 0, .on = true, .lane = 1, .pitch = 60, .velocity = 60, .drum = false };
        const plain = play(m, note, null);
        try expect(plain[0] > 0.001);
        const one = play(m, note, .{ .frame = 0, .lane = 1, .number = midi.pressure, .value = 1, .pitch = 60 });
        const other = play(m, note, .{ .frame = 0, .lane = 1, .number = midi.pressure, .value = 1, .pitch = 61 });
        const all = play(m, note, .{ .frame = 0, .lane = 1, .number = midi.pressure, .value = 1 });
        try expect(one[0] > 1.4 * plain[0] and all[0] > 1.4 * plain[0]);
        try expect(other[0] < 1.2 * plain[0]);
        var finger = note;
        finger.member = member;
        const bent = play(m, finger, .{ .frame = 0, .lane = 1, .number = midi.bend, .value = 0.25, .member = member });
        const straight = play(m, finger, null);
        if (kind == .wolf16) {
            try expect(@abs(straight[1] - 262) < 6);
            try expect(@abs(bent[1] - 523) < 8);
        } else try expect(bent[1] > 1.7 * straight[1]);
    }
}

test "polyphony limits switch while keys are held and release on rewiring" {
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = sig.block };
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.count = @splat(0);
    in.voices = 1;
    in.part_count = 0;
    in.asleep = 0;
    in.pads = &@splat(null);
    var list = sig.Notes{};
    in.notes[0] = &list;
    in.note_count = 1;
    for ([_]Module.Kind{ .reef, .grain }) |kind| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        list.clear();
        in.rewired = false;
        for (48..60) |n| try expect(list.push(.{ .frame = @intCast(n - 48), .lane = 0, .pitch = @intCast(n), .velocity = 96, .drum = false, .on = true }));
        for ([_]i32{ 0, 1, 8, 4, 0, 1 }, 0..) |limit, j| {
            if (j != 0) try expect(m.setNamed("VOICES", limit));
            m.process(in, &ctx, 0, ctx.frames);
            list.clear();
            const expected: usize = if (limit == 0) 12 else @intCast(limit);
            if (kind == .reef) {
                for (48..60) |k| try expect((m.state.reef.voice.held[k] != 0) == (k >= 60 - expected));
            } else {
                const keys = m.state.grain.engine.playedKeys();
                try std.testing.expectEqual(expected, keys.len);
                try std.testing.expectEqual(59, keys[keys.len - 1].key);
            }
        }
        try expect(list.push(.{ .frame = 5, .lane = 0, .pitch = 59, .velocity = 0, .drum = false, .on = false }));
        m.process(in, &ctx, 0, ctx.frames);
        if (kind == .reef) {
            try expect(m.state.reef.voice.held[58] == 1 and m.state.reef.voice.held[59] == 0);
        } else {
            try std.testing.expectEqual(58, m.state.grain.engine.playedKeys()[0].key);
        }
        list.clear();
        in.rewired = true;
        m.process(in, &ctx, 0, ctx.frames);
        if (kind == .reef) {
            try std.testing.expectEqual(0, m.state.reef.voice.count);
        } else {
            try std.testing.expectEqual(0, m.state.grain.engine.held);
        }
    }
}
