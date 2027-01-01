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

test "Grain helpers expose the original parameters to the rack, automation and CV" {
    const controls = @import("grain").controls;
    const m = try Module.create(alloc, .grain, 1, 48000);
    defer m.release();
    for ([_]controls.Id{
        .freeze,  .stretch, .speed,   .fit,      .length, .seed,   .swing,
        .ratchet, .max,     .fade_in, .fade_out, .fine,   .window,
    }) |id| {
        const i = @backingInt(id);
        const p = controls.specs[i];
        try std.testing.expectEqual(i, m.settingIndex(p.name).?);
        try std.testing.expectEqual(p.initial, m.get(i));
        try expect(!m.hides(i) and m.moves(i));
        try std.testing.expectEqual(i, m.cvParam(m.cvInput(i).?).?);
    }
    for ([_]controls.Id{ .tap, .stutter, .scatter, .delay }) |id| try expect(m.hides(@backingInt(id)));
}

fn grainKey(list: *sig.Notes) !*Module.Inputs {
    try expect(list.push(.{ .frame = 0, .lane = 1, .pitch = 60, .velocity = 100, .drum = false, .on = true }));
    const in = try alloc.create(Module.Inputs);
    in.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    in.notes[0] = list;
    return in;
}

test "Grain helpers apply a Position change on the frame of a new key" {
    const m = try Module.create(alloc, .grain, 1, 48000);
    defer m.release();
    var notes = sig.Notes{};
    const in = try grainKey(&notes);
    defer alloc.destroy(in);
    in.count[1] = 1;
    in.values[1][0][0] = sig.both(0.75);
    try expect(m.setNamed("POSITION", 50) and m.setNamed("SPRAY", 0));
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 1 };
    m.process(in, &ctx, 0, 1);
    const e = &m.state.grain.engine;
    try expect(e.n > 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), e.voices[0].pan_pos, 1e-6);
}

test "Grain helpers reverse and freeze a scan, then fit it to the host transport" {
    const m = try Module.create(alloc, .grain, 1, 48000);
    defer m.release();
    var notes = sig.Notes{};
    const in = try grainKey(&notes);
    defer alloc.destroy(in);
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    const e = &m.state.grain.engine;
    try expect(m.setNamed("Stretch", 1) and m.setNamed("Speed", -100));
    m.process(in, &ctx, 0, ctx.frames);
    notes.clear();
    const backwards = e.scan;
    try expect(backwards > 0.99 and backwards < 1);
    try expect(m.setNamed("Freeze", 1) and m.setNamed("Fit to", 1));
    ctx.position = 960;
    m.process(in, &ctx, 0, ctx.frames);
    try std.testing.expectEqual(backwards, e.scan);
    try expect(m.setNamed("Freeze", 0));
    ctx.position = 1920;
    ctx.tempo = 60;
    ctx.increment = 0.02;
    m.process(in, &ctx, 0, ctx.frames);
    // Two beats into a four-beat bar, plus a block at the new tempo.
    try std.testing.expectApproxEqAbs(@as(f64, 0.5 + @as(f64, sig.block) / 192000.0), e.scan, 1e-8);
}

/// With short grains and no tails only a second strike can sound midway
/// through the first sixteenth (frame 3000 at 120 BPM).
fn grainStrike(chance: i32, seed: i32) ![sig.block]sig.Pair {
    const m = try Module.create(alloc, .grain, 1, 48000);
    defer m.release();
    var notes = sig.Notes{};
    const in = try grainKey(&notes);
    defer alloc.destroy(in);
    for ([_][]const u8{ "SIZE", "DENSITY", "REVERB", "Delay", "Scatter" }) |name| try expect(m.setNamed(name, 0));
    try expect(m.setNamed("Rhythm loop", 1) and m.setNamed("Grid", 2));
    try expect(m.setNamed("Ratchet", chance) and m.setNamed("Ratchet max", 2));
    try expect(m.setNamed("Loop seed", seed));
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    while (ctx.position < 120) : (ctx.position += ctx.increment * sig.block) {
        m.process(in, &ctx, 0, ctx.frames);
        notes.clear();
    }
    m.process(in, &ctx, 0, ctx.frames);
    return m.out[0].audio.data[0];
}

test "Grain helpers split a held key on the grid and repeat the sound for a given seed" {
    const plain = try grainStrike(0, 11);
    const doubled = try grainStrike(100, 11);
    const again = try grainStrike(100, 11);
    const changed = try grainStrike(100, 12);
    var peak: f32 = 0;
    var difference: f32 = 0;
    for (plain, doubled, again, changed) |a, b, c, d| {
        try expect(@abs(a[0]) < 1e-6);
        try std.testing.expectEqual(b, c);
        peak = @max(peak, @abs(b[0]));
        difference = @max(difference, @abs(b[0] - d[0]));
    }
    try expect(peak > 1e-5 and difference > 1e-5);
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
