test {
    _ = @import("canyon_demo_tests.zig");
}
const std = @import("std");
const Canyon = @import("canyon.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Wolf = @import("drums").Wolf16;
const Drum = @import("../rack/drum.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const fails = std.testing.expectError;

fn sample(s: *Session, pad: u8, x: []const f32) !*Module {
    for (s.patch.modules.items) |rack| if (rack.kind == .drums) {
        try s.setPad(rack.id, pad, .wolf16);
        const m = s.patch.onPad(rack.id, pad).?;
        Session.setSample(m, try Wolf.Own.init(alloc, "Taps", 10000, x));
        return rack;
    };
    return error.NoRack;
}

fn sound(m: *Module) *const Wolf.Own {
    return Session.sampler(m).?.latest.?;
}

test "Drum Station slices the trim in playback order, preserving the kit through undo and save" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var wave: [1025]f32 = undefined;
    for (&wave, 0..) |*x, k| x.* = @as(f32, @floatFromInt(k)) / 512 - 1;
    const rack = try sample(s, 3, &wave);
    const src = s.patch.onPad(rack.id, 3).?;
    const other = s.patch.onPad(rack.id, 7).?;
    try expect(src.setNamed("TUNE", -41));
    try expect(src.setNamed("DRIVE", 16));
    try expect(src.setNamed("MODEL", 1));
    try expect(src.setNamed("START", 75));
    try expect(src.setNamed("END", 25));
    try expect(src.setNamed("REVERSE", 1));
    const preview = try Canyon.boundaries(src, 4, .equal);
    try std.testing.expectEqualSlices(usize, &.{ 256, 384, 512, 640, 769 }, preview[0..5]);
    rack.set(Drum.level + 3, 61);
    rack.set(Drum.side + 3, -21);
    rack.set(Drum.choke + 3, 4);
    rack.set(Drum.solo + 3, 1);
    const macros = try s.put(.macros, 2, s.strip().module.id);
    try s.patch.lead(.{ .from = macros.id, .macro = 3, .to = src.id, .index = 1 });
    try s.history.mark(s);
    const old = s.patch.onPad(rack.id, 5).?;
    const serial = s.engine.serial;
    try fails(error.OccupiedPads, Canyon.slice(s, rack.id, 3, 4, .equal, false));
    try equal(serial, s.engine.serial);
    try equal(old, s.patch.onPad(rack.id, 5).?);
    try Canyon.slice(s, rack.id, 3, 4, .equal, true);
    try equal(serial + 1, s.engine.serial);
    try s.history.mark(s);
    try equal(other, s.patch.onPad(rack.id, 7).?);
    try equal(src.id, s.patch.onPad(rack.id, 3).?.id);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const loaded = try Project.read(alloc, 48000, text);
    defer loaded.destroy();
    for ([_]*Session{ s, loaded }) |session| {
        const r = session.patch.find(rack.id).?;
        const lead = session.patch.leader(session.patch.onPad(r.id, 3).?.id, 1).?;
        try equal(macros.id, lead.from);
        try equal(3, lead.macro);
        for (0..4) |i| {
            const pad = 3 + i;
            const m = session.patch.onPad(r.id, @intCast(pad)).?;
            const k = 3 - i;
            const a = 256 + 513 * k / 4;
            const b = 256 + 513 * (k + 1) / 4;
            try std.testing.expectEqualSlices(u8, sound(src).pcm[2 * a .. 2 * b], sound(m).pcm);
            try equal(10000, sound(m).sample.rate);
            for (m.about.params, 0..) |param, j| {
                const expected = if (std.mem.eql(u8, param.name, "START")) 0 else if (std.mem.eql(u8, param.name, "END")) 100 else src.get(j);
                try equal(expected, m.get(j));
            }
            for (Drum.controls) |base| try equal(rack.get(Drum.control(base, 3)), r.get(Drum.control(base, pad)));
        }
    }
    try expect(try s.history.undo(s));
    try equal(src, s.patch.onPad(rack.id, 3).?);
    try equal(wave.len, sound(src).sample.clean.len);
    try equal(old, s.patch.onPad(rack.id, 5).?);
    try expect(try s.history.redo(s));
    try equal(129, sound(s.patch.onPad(rack.id, 3).?).sample.clean.len);
}

test "Drum Station finds nearby attacks, leaves steady regions on the grid and partitions every frame" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var x: [10000]f32 = @splat(0);
    for ([_]usize{ 1800, 7850 }) |i| @memset(x[i..][0..400], -0.75);
    const rack = try sample(s, 0, &x);
    for (1..4) |i| try s.setPad(rack.id, @intCast(i), null);
    const preview = try Canyon.boundaries(s.patch.onPad(rack.id, 0).?, 4, .attacks);
    try Canyon.slice(s, rack.id, 0, 4, .attacks, false);
    var frames: usize = 0;
    for (0..4) |i| {
        const part = sound(s.patch.onPad(rack.id, @intCast(i)).?).sample.clean;
        try equal(preview[i], frames);
        if (i == 2) try equal(5000, frames);
        if (i == 1 or i == 3) {
            const onset: usize = if (i == 1) 1800 else 7850;
            try expect(frames < onset and onset - frames < 80);
            try expect(part[onset - frames] < -20000);
        }
        frames += part.len;
    }
    try equal(x.len, frames);
    try equal(x.len, preview[4]);
    rack.poked.store(1 << 1, .monotonic);
    var audio: [1024]@import("../rack/signal.zig").Pair = undefined;
    s.engine.render(&audio);
    var peak: f32 = 0;
    for (&audio) |y| peak = @max(peak, @reduce(.Max, @abs(y)));
    try expect(peak > 0.001 and std.math.isFinite(peak));
}

test "Drum Station copies synths and loaded sounds independently and swaps pad mix settings" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const rack = try sample(s, 2, &@as([256]f32, @splat(0.25)));
    const src = s.patch.onPad(rack.id, 2).?;
    rack.set(Drum.mute + 2, 1);
    rack.set(Drum.side + 2, 19);
    rack.set(Drum.bus(2), 4);
    rack.set(Drum.insert(2, 1), 8);
    rack.set(Drum.insert(2, 1) + 1, 96);
    try expect(src.setNamed("SOUND", 1));
    try fails(error.NoPadSample, Canyon.slice(s, rack.id, 2, 2, .equal, true));
    try fails(error.OccupiedPads, Canyon.copy(s, rack.id, 2, 1, false));
    try s.setPad(rack.id, 1, null);
    try Canyon.copy(s, rack.id, 2, 1, false);
    const dup = s.patch.onPad(rack.id, 1).?;
    try equal(1, dup.get(0));
    try expect(sound(dup) != sound(src));
    try std.testing.expectEqualSlices(u8, sound(src).pcm, sound(dup).pcm);
    try std.testing.expectEqualSlices(u8, sound(src).bytes, sound(dup).bytes);
    const synth = s.patch.onPad(rack.id, 0).?;
    const side = rack.get(Drum.side);
    try Canyon.swap(s, rack.id, 0, 1);
    try equal(dup, s.patch.onPad(rack.id, 0).?);
    try equal(1, rack.get(Drum.mute));
    try equal(19, rack.get(Drum.side));
    try equal(4, rack.get(Drum.bus(0)));
    try equal(0, rack.get(Drum.bus(1)));
    try equal(8, rack.get(Drum.insert(0, 1)));
    try equal(96, rack.get(Drum.insert(0, 1) + 1));
    try equal(0, rack.get(Drum.insert(1, 1)));
    try equal(side, rack.get(Drum.side + 1));
    try equal(synth, s.patch.onPad(rack.id, 1).?);
    try Canyon.copy(s, rack.id, 1, 2, true);
    const child = s.patch.onPad(rack.id, 2).?;
    try equal(synth.kind, child.kind);
    for (0..synth.params.len) |i| try equal(synth.get(i), child.get(i));
    try equal(0, rack.get(Drum.mute + 2));
    try s.setPad(rack.id, 1, null);
    try Canyon.swap(s, rack.id, 0, 1);
    try expect(s.patch.onPad(rack.id, 0) == null);
    try equal(dup, s.patch.onPad(rack.id, 1).?);
    try fails(error.EmptyPad, Canyon.copy(s, rack.id, 0, 1, true));
    try fails(error.SamePad, Canyon.swap(s, rack.id, 1, 1));
}

test "Drum Station validates ranges and rolls back even when the new audio plan fails" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const rack = try sample(s, 0, &@as([128]f32, @splat(0)));
    const src = s.patch.onPad(rack.id, 0).?;
    const old = s.patch.onPad(rack.id, 1).?;
    try fails(error.NoPadSample, Canyon.slice(s, rack.id, 2, 2, .equal, true));
    try fails(error.NotEnoughPads, Canyon.slice(s, rack.id, Drum.pads - 1, 2, .equal, true));
    try fails(error.NotEnoughPads, Canyon.slice(s, rack.id, 0, 3, .equal, true));
    try expect(src.setNamed("START", 50));
    try fails(error.TrimTooShort, Canyon.slice(s, rack.id, 0, 16, .attacks, true));
    try expect(src.setNamed("START", 0));
    const track = s.strip().module;
    try s.patch.connect(track, Track.all, track, 0);
    try fails(error.NoteLoop, Canyon.slice(s, rack.id, 0, 16, .attacks, true));
    try fails(error.NoteLoop, Canyon.copy(s, rack.id, 0, 1, true));
    try fails(error.NoteLoop, Canyon.swap(s, rack.id, 0, 1));
    try equal(src, s.patch.onPad(rack.id, 0).?);
    try equal(old, s.patch.onPad(rack.id, 1).?);
    s.patch.disconnect(.{ .from = track.id, .output = Track.all, .to = track.id, .input = 0 });
    try Canyon.slice(s, rack.id, 0, 16, .attacks, true);
    for (0..16) |i| try equal(8, sound(s.patch.onPad(rack.id, @intCast(i)).?).sample.clean.len);
}

test "Drum Station fills all eight banks from one sample and retains each pad after reload" {
    for ([_]usize{ 48, 64, 128 }) |count| try checkSliceCount(count);
}

fn checkSliceCount(count: usize) !void {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const wave: [Drum.pads * 16]f32 = @splat(0.1);
    const rack = try sample(s, 0, wave[0 .. count * 16]);
    rack.set(Drum.control(Drum.sustain, 0), -30);
    try Canyon.slice(s, rack.id, 0, count, .equal, true);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const loaded = try Project.read(alloc, 48000, text);
    defer loaded.destroy();
    for ([_]*Session{ s, loaded }) |session| {
        const r = session.patch.find(rack.id).?;
        for (0..count) |i| {
            try equal(16, sound(session.patch.onPad(r.id, @intCast(i)).?).sample.clean.len);
            try equal(-30, r.get(Drum.control(Drum.sustain, i)));
        }
    }
}

test "Drum Station cycles gate whole rolls and groups share a repeatable threshold" {
    var a = Track.Clip.Played{ .start = 0, .lane = Track.drum_lane, .pitch = 36, .velocity = 100, .length = 240 };
    for ([_]u16{ 0xffff, 1, 0xfffe, 0x5555, 0xaaaa, 0x9249, 0x2492, 0x4924, 0x1111, 0x2222, 0x4444, 0x8888, 0x0101, 0x8080 }, 0..) |mask, condition| {
        a.condition = @intCast(condition);
        for (0..16) |pass| try equal((mask >> @intCast(pass)) & 1 != 0, a.comes(@intCast(pass)));
    }
    a.condition = 0;
    a.chance = 50;
    a.chance_group = 7;
    var b = a;
    b.start = 720;
    b.pitch = 83;
    b.repeats = 4;
    var landed: usize = 0;
    var independent = false;
    for (0..256) |i| {
        const pass: i64 = @intCast(i);
        const hit = a.comes(pass);
        landed += @intFromBool(hit);
        try equal(hit, b.comes(pass));
        var accent = b;
        accent.chance = 20;
        if (accent.comes(pass)) try expect(hit);
        var free = a;
        free.chance_group = 0;
        independent = independent or free.comes(pass) != hit;
    }
    try expect(landed > 0 and landed < 256 and independent);
}

test "Drum Station a saved 16-pad kit retains GM cymbals until the corresponding pad is assigned" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Project.gather(a, s, 0, null);
    const entries = try a.dupe(Project.File.Entry, f.modules);
    f.modules = entries;
    const id = for (entries) |*e| {
        if (!std.mem.eql(u8, e.kind, "drums")) continue;
        e.settings = e.settings[0..80];
        break e.id;
    } else return error.NoRack;
    const loaded = try Project.read(alloc, 48000, try Project.textOf(a, a, &f, .whole));
    defer loaded.destroy();
    const kit = loaded.patch.find(id).?;
    try equal(13, Drum.padFor(kit, 52));
    try equal(15, Drum.padFor(kit, 53));
    try loaded.setPad(id, 16, .pulsar_snare);
    try equal(16, Drum.padFor(kit, 52));
    try equal(15, Drum.padFor(kit, 53));
    const again = try Project.read(alloc, 48000, try Project.write(a, loaded));
    defer again.destroy();
    try equal(16, Drum.padFor(again.patch.find(id).?, 52));
    try equal(15, Drum.padFor(again.patch.find(id).?, 53));
    try again.setPad(id, 16, null);
    try equal(13, Drum.padFor(again.patch.find(id).?, 52));
}
