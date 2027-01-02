const std = @import("std");
const Drum = @import("drum.zig");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

const Rack = struct {
    m: *Module,
    in: *Module.Inputs,
    pads: [Drum.pads]?*Module = @splat(null),
    notes: [2]sig.Notes = @splat(.{}),

    fn init() !Rack {
        const m = try Module.create(alloc, .drums, 1, 48000);
        errdefer m.release();
        const in = try alloc.create(Module.Inputs);
        in.rewired = false;
        return .{ .m = m, .in = in };
    }
    fn deinit(r: *Rack) void {
        for (r.pads) |c| if (c) |pad| pad.release();
        alloc.destroy(r.in);
        r.m.release();
    }
    fn add(r: *Rack, i: usize) !void {
        r.pads[i] = try Module.create(alloc, .monster_hat, @intCast(i + 2), 48000);
    }
    fn note(r: *Rack, cable: usize, key: u7, frame: u16, on: bool) !void {
        try expect(r.notes[cable].push(.{ .frame = frame, .pitch = key, .lane = 3, .on = on, .velocity = 110, .drum = true }));
    }
    fn run(r: *Rack, from: usize, to: usize) void {
        r.in.pads = &r.pads;
        r.in.note_count = r.notes.len;
        for (&r.notes, 0..) |*list, i| r.in.notes[i] = list;
        r.m.state.drums.process(r.m, r.in, from, to);
        if (to == sig.block) for (&r.notes) |*list| list.clear();
    }
    fn blocks(r: *Rack, n: usize) void {
        for (0..n) |_| r.run(0, sig.block);
    }
    fn awake(r: *Rack, i: usize) bool {
        return r.pads[i].?.state.drum.awake;
    }
};

test "Drum Station leaves old parameter IDs intact and supports multiple solos and an automated mute" {
    var r = try Rack.init();
    defer r.deinit();
    for ([_]usize{ 0, 6, 10, 15 }) |i| try r.add(i);
    try equal(0, Drum.level);
    try equal(16, Drum.side);
    try equal(32, Drum.choke);
    try expect(r.m.setNamed("SOLO 16", 1) and r.m.get(Drum.solo + 15) == 1);
    try expect(r.m.moves(Drum.mute + 10) and r.m.moves(Drum.solo + 15));
    r.m.set(Drum.solo + 6, 1);
    r.m.set(Drum.solo + 10, 1);
    r.m.ride(Drum.mute + 10, 1, 1, 1);
    // Alternating mouse and MIDI strikes pass through the same mixer.
    r.m.poked.store((1 << 0) | (1 << 15), .monotonic);
    try r.note(0, 42, 1, true);
    try r.note(0, 46, 2, true);
    r.blocks(1);
    try expect(!r.awake(0) and r.awake(6) and !r.awake(10) and r.awake(15));
    r.m.free(Drum.mute + 10);
    r.m.poked.store(1 << 10, .monotonic);
    r.blocks(1);
    try expect(r.awake(10));
}

test "Drum Station live mute and solo fade a playing voice to sleep, then a fresh hit can sound" {
    for ([_]usize{ Drum.mute + 10, Drum.solo + 6 }) |control| {
        var r = try Rack.init();
        defer r.deinit();
        try r.add(6);
        try r.add(10);
        try r.note(0, 46, 0, true);
        r.blocks(8);
        try expect(r.awake(10));
        r.m.set(control, 1);
        r.run(0, 1);
        const fade = r.pads[10].?.state.drum.mix.fade;
        try expect(r.awake(10) and fade > 0.98 and fade < 1);
        r.run(1, sig.block);
        try expect(r.pads[10].?.state.drum.mix.fade < fade);
        r.blocks(8);
        try expect(!r.awake(10));
        for (r.m.out[0].audio.data[0]) |x| try equal(sig.both(0), x);
        r.m.set(control, 0);
        r.blocks(1);
        try expect(!r.awake(10));
        try r.note(0, 46, 0, true);
        r.blocks(1);
        try expect(r.awake(10));
        try equal(1, r.pads[10].?.state.drum.mix.fade);
    }
}

test "Drum Station muted and empty pads cannot choke or silence another pad" {
    var r = try Rack.init();
    defer r.deinit();
    try r.add(6);
    try r.add(10);
    for ([_]usize{ 5, 6, 10 }) |i| r.m.set(Drum.choke + i, 4);
    r.m.set(Drum.solo + 5, 1);
    r.m.set(Drum.mute + 6, 1);
    try r.note(0, 46, 0, true);
    try r.note(0, 41, 1, true);
    try r.note(0, 42, 2, true);
    r.blocks(1);
    r.m.poked.store((1 << 5) | (1 << 6), .monotonic);
    r.blocks(12);
    try expect(r.awake(10) and !r.awake(6));
    r.m.set(Drum.mute + 6, 0);
    r.m.poked.store(1 << 6, .monotonic);
    r.blocks(12);
    try expect(!r.awake(10) and r.awake(6));
}

test "Drum Station orders a full cable and late strikes across cables with stable ties and split blocks" {
    var r = try Rack.init();
    defer r.deinit();
    try r.add(6);
    try r.add(10);
    r.m.set(Drum.choke + 6, 1);
    r.m.set(Drum.choke + 10, 1);
    for (0..255) |j| try r.note(0, 46, @intCast(63 - (j % 64)), false);
    try r.note(0, 42, 60, true);
    try r.note(1, 46, 20, true);
    try r.note(1, 46, 60, true);
    r.run(0, 20);
    try expect(!r.awake(10) and !r.awake(6));
    r.run(20, 60);
    try expect(r.awake(10) and !r.awake(6));
    r.run(60, sig.block);
    try expect(r.awake(10) and r.awake(6));
    r.blocks(12);
    try expect(r.awake(10) and !r.awake(6));
}

test "Drum Station follows a ringing voice through a pad swap during a mute" {
    var r = try Rack.init();
    defer r.deinit();
    try r.add(6);
    try r.add(10);
    r.m.poked.store((1 << 6) | (1 << 10), .monotonic);
    r.blocks(1);
    r.m.set(Drum.mute + 10, 1);
    r.blocks(1);
    std.mem.swap(?*Module, &r.pads[6], &r.pads[10]);
    r.m.set(Drum.mute + 6, 1);
    r.m.set(Drum.mute + 10, 0);
    r.blocks(12);
    try expect(!r.awake(6) and r.awake(10));
    r.blocks(1600);
    try equal(0, r.pads[6].?.level.load(.monotonic));
}

test "Drum Station retires an empty sampler on a short audio callback" {
    var r = try Rack.init();
    defer r.deinit();
    r.pads[0] = try Module.create(alloc, .wolf16, 2, 48000);
    try expect(r.pads[0].?.setNamed("SOUND", 8)); // Own sample, none loaded.
    try r.note(0, 36, 0, true);
    r.run(0, 32);
    try expect(!r.awake(0));
}

test "128 pad mixer controls have unique reversible indices including automation beyond 255" {
    var r = try Rack.init();
    defer r.deinit();
    try equal(128, Drum.pads);
    var seen: [Drum.legacy]bool = @splat(false);
    for (0..Drum.pads) |i| {
        try equal(i, Drum.padOf(Drum.keyOf(@intCast(i))));
        for (Drum.controls) |base| {
            const k = Drum.control(base, i);
            try expect(!seen[k] and r.m.moves(k));
            seen[k] = true;
            try equal(i, Drum.padAt(k));
            try equal(base, Drum.controlAt(k));
            if (i < Drum.bank) try equal(base + i, k);
        }
    }
    for (seen) |was| try expect(was);
    try expect(!r.m.moves(Drum.legacy));
    try expect(r.m.setNamed("SUSTAIN 48", -45));
    const last = Drum.control(Drum.sustain, 47);
    try expect(last > 255);
    try equal(-45, r.m.get(last));
    r.m.ride(last, 1, 1, 1);
    try equal(100, r.m.nearest(last));
    try equal(0, r.m.nearest(Drum.control(Drum.sustain, 15)));
}

test "48 simultaneous notes, high mouse bits and split callbacks reach independent voices" {
    var r = try Rack.init();
    defer r.deinit();
    for (0..48) |i| {
        try r.add(i);
        try r.note(i % 2, Drum.keyOf(@intCast(i)), @intCast(i), true);
    }
    r.run(0, 27);
    for (0..48) |i| try equal(i < 27, r.awake(i));
    r.run(27, sig.block);
    for (0..48) |i| try expect(r.awake(i));
    r.m.set(Drum.control(Drum.solo, 47), 1);
    r.blocks(12);
    for (0..48) |i| try equal(i == 47, r.awake(i));
    r.m.set(Drum.control(Drum.solo, 47), 0);
    r.m.set(Drum.control(Drum.choke, 47), 2);
    r.m.set(Drum.control(Drum.choke, 16), 2);
    r.m.poked.store((1 << 16) | (1 << 47), .monotonic);
    r.blocks(12);
    try expect(!r.awake(16) and r.awake(47));
    try r.note(0, 52, 15, true);
    r.blocks(12);
    try expect(r.awake(16) and !r.awake(47));
}

test "empty upper keys are silent on new kits and retain individual GM aliases on old kits" {
    var r = try Rack.init();
    defer r.deinit();
    try r.add(13);
    try r.note(0, 52, 0, true);
    r.blocks(1);
    try expect(!r.awake(13));
    r.m.set(Drum.legacy, 1);
    try equal(13, Drum.padFor(r.m, 52));
    try r.note(0, 52, 0, true);
    r.blocks(1);
    try expect(r.awake(13));
    var patch = @import("patch.zig"){ .alloc = alloc, .rate = 48000 };
    defer patch.deinit();
    const kit = try patch.add(.drums);
    kit.set(Drum.legacy, 1);
    _ = try patch.setPad(kit, 7, .wolf16);
    try equal(13, Drum.padFor(kit, 52));
    _ = try patch.setPad(kit, 16, .monster_hat);
    try equal(16, Drum.padFor(kit, 52));
    try equal(13, Drum.padFor(kit, 55));
    try equal(8, Drum.padFor(kit, 82));
    const wolf = (try patch.setPad(kit, 47, .wolf16)).?;
    try equal(47, Drum.padFor(kit, 83));
    try equal(8, Drum.padFor(kit, 82));
    _ = try patch.setPad(kit, 16, null);
    try equal(13, Drum.padFor(kit, 52));
    try equal(47, Drum.padFor(kit, 83));
    // Moving a voice directly is how swap and undo change pad membership.
    wolf.pad = 46;
    const plan = try patch.compile();
    defer plan.destroy();
    try equal(46, Drum.padFor(kit, 82));
    try equal(1, Drum.padFor(kit, 83));
    try equal(13, Drum.padFor(kit, 52));
    patch.remove(kit.id);
    try equal(0, patch.modules.items.len);
}

test "legacy routing uses the playing plan's pads and a muted upper pad cannot sound a GM alias" {
    var r = try Rack.init();
    defer r.deinit();
    for ([_]usize{ 8, 13, 16 }) |i| try r.add(i);
    r.m.set(Drum.legacy, 1);
    // The editor has already moved the sound from key 52 to 82. The
    // currently playing plan still owns the previous layout.
    r.m.state.drums.markPad(46, true);
    try equal(13, Drum.padFor(r.m, 52));
    try equal(46, Drum.padFor(r.m, 82));
    r.m.set(Drum.control(Drum.mute, 16), 1);
    try r.note(0, 52, 0, true);
    r.blocks(1);
    try expect(!r.awake(13) and !r.awake(16));
    r.m.set(Drum.control(Drum.mute, 16), 0);
    try r.note(0, 52, 0, true);
    try r.note(0, 82, 1, true);
    r.blocks(1);
    try expect(r.awake(16) and r.awake(8) and !r.awake(13));
    try r.note(0, 55, 0, true);
    r.blocks(1);
    try expect(r.awake(13));
}

test "per-pad attack shapes the leading edge and sustain shapes the tail of a Wolf hit" {
    const Session = @import("../app/session.zig");
    var wave: [8192]f32 = undefined;
    for (&wave, 0..) |*x, i| x.* = 0.25 * @sin(2 * std.math.pi * @as(f32, @floatFromInt(i % 64)) / 64);
    var r = try Rack.init();
    defer r.deinit();
    // Same sample hard panned to each side. Only pad 48 is processed.
    for ([_]usize{ 0, 47 }) |i| {
        const m = try Module.create(alloc, .wolf16, @intCast(i + 2), 48000);
        r.pads[i] = m;
        m.parent = r.m.id;
        m.pad = @intCast(i);
        Session.setSample(m, try .init(alloc, "Pulse", 48000, &wave));
        r.m.set(Drum.control(Drum.side, i), if (i == 0) -100 else 100);
    }
    r.m.set(Drum.control(Drum.attack, 47), 100);
    r.m.set(Drum.control(Drum.sustain, 47), -100);
    r.m.poked.store(1 | (1 << 47), .monotonic);
    var start = sig.both(0);
    var end = sig.both(0);
    for (0..96) |b| {
        r.blocks(1);
        for (r.m.out[0].audio.data[0]) |x| {
            if (b < 2) start += @abs(x);
            if (b > 90) end += @abs(x);
        }
    }
    try expect(start[0] > 0.1 and start[1] > 2 * start[0]);
    try expect(end[0] > 0.1 and end[1] < 0.4 * end[0]);
    // Bypassing a live shaper returns to the exact dry signal after smoothing.
    r.m.set(Drum.control(Drum.attack, 47), 0);
    r.m.set(Drum.control(Drum.sustain, 47), 0);
    r.blocks(10);
    for (r.m.out[0].audio.data[0]) |x| try equal(x[0], x[1]);
}

test "Drum Station upper click word triggers pad 128 independently and effects run in series" {
    const Session = @import("../app/session.zig");
    var wave: [4096]f32 = undefined;
    for (&wave, 0..) |*x, i| x.* = 0.13 * @sin(0.14 * @as(f32, @floatFromInt(i)));
    var r = try Rack.init();
    defer r.deinit();
    for ([_]usize{ 0, 127 }) |pad| {
        const m = try Module.create(alloc, .wolf16, @intCast(2 + pad), 48000);
        r.pads[pad] = m;
        m.parent = r.m.id;
        m.pad = @intCast(pad);
        Session.setSample(m, try .init(alloc, "Vector", 48000, &wave));
        r.m.set(Drum.control(Drum.side, pad), if (pad == 0) -100 else 100);
        Drum.audition(r.m, pad);
    }
    r.blocks(1);
    try expect(r.awake(0) and r.awake(127));
    for (r.m.out[0].audio.data[0]) |x| try equal(x[0], x[1]);
    const a = Drum.insert(127, 0);
    const b = Drum.insert(127, 1);
    try equal(127, Drum.padAt(b + 1));
    try equal(127, Drum.padAt(Drum.insert(127, 2) + 1));
    r.m.set(a, 1);
    r.m.set(a + 1, 100);
    r.m.set(b, 2);
    r.m.set(b + 1, 100);
    r.blocks(1);
    var difference: f32 = 0;
    for (r.m.out[0].audio.data[0]) |x| {
        const driven = 12 * x[0] / (1 + @abs(12 * x[0])) * 0.67;
        try std.testing.expectApproxEqAbs(@sin(driven * 10) * 0.64, x[1], 0.0001);
        difference += @abs(x[0] - x[1]);
    }
    try expect(difference > 1);
    for (1..Drum.fx_names.len) |kind| {
        r.m.set(Drum.insert(127, 2), @intCast(kind));
        r.blocks(1);
        for (r.m.out[0].audio.data[0]) |x| try expect(std.math.isFinite(x[1]) and @abs(x[1]) < 8);
    }
}

test "Drum Station hears each drum synth as one centered mono source before pad effects" {
    const voices = @import("drums").titles.voices;
    for (voices, 0..) |voice, i| {
        errdefer std.debug.print("Pad voice {s}\n", .{voice.name});
        var r = try Rack.init();
        defer r.deinit();
        const kind = Module.drum(voice.kind);
        try equal(voice.kind, Module.synthOf(kind).?);
        try std.testing.expectEqualStrings(voice.name, Module.describe(kind).name);
        const pad = Drum.pads - 1 - i;
        const m = try Module.create(alloc, kind, 2, 48000);
        r.pads[pad] = m;
        m.parent = r.m.id;
        m.pad = @intCast(pad);
        Drum.audition(r.m, pad);
        var peak: f32 = 0;
        for (0..(9600 / sig.block + 1)) |_| {
            r.run(0, sig.block);
            for (r.m.out[0].audio.data[0]) |v| {
                try expect(std.math.isFinite(v[0]));
                try equal(v[0], v[1]);
                peak = @max(peak, @abs(v[0]));
            }
        }
        try expect(peak > 0.00001);
    }
}

test "Kit Rack sends each pad to exactly one post-fader output with a safe main fallback" {
    var r = try Rack.init();
    defer r.deinit();
    try r.add(127);
    const m = r.m;
    try equal(Drum.outputs.len + Drum.pads, m.out.len);
    for (0..m.out.len) |i| try equal(i < Drum.outputs.len, m.shows(true, i));
    try equal(127, Drum.padAt(Drum.bus(127)));
    for ([_]u3{ 0, 1, 2, 3, 4, 0 }) |port| {
        m.state.drums.fed = if (port != 0) @as(u8, 1) << port else 1;
        m.set(Drum.bus(127), if (port != 0) port else 4);
        m.set(Drum.control(Drum.side, 127), 100);
        Drum.audition(m, 127);
        var peak: f32 = 0;
        for (0..16) |_| {
            r.run(0, 13);
            r.run(13, sig.block);
            for (m.out, 0..) |out, j| for (out.audio.data[0]) |sample| {
                try equal(@as(f32, 0), sample[0]);
                if (j == port) peak = @max(peak, @abs(sample[1])) else try equal(@as(f32, 0), sample[1]);
            };
        }
        try expect(peak > 0.0001);
    }
}

test "Drum Station step sends split post-fader audio and reset on the next hit" {
    var r = try Rack.init();
    defer r.deinit();
    try r.add(0);
    r.m.state.drums.fed = 31;
    try r.note(0, Drum.keyOf(0), 7, true);
    r.notes[0].items[0].locks = @bitCast(Drum.Locks{ .pitch = 5, .filter = 63, .a = 31, .c = 15 });
    r.run(0, 13);
    r.run(13, sig.block);
    var peak: f32 = 0;
    for (0..sig.block) |i| {
        const main = r.m.out[0].audio.data[0][i][0];
        try equal(main, r.m.out[1].audio.data[0][i][0]);
        try equal(@as(f32, 0), r.m.out[2].audio.data[0][i][0]);
        try equal(main * (@as(f32, 15) / 31), r.m.out[3].audio.data[0][i][0]);
        peak = @max(peak, @abs(main));
    }
    try expect(peak > 0);
    try r.note(0, Drum.keyOf(0), 0, true);
    r.blocks(1);
    for (r.m.out[1].audio.data[0]) |pair| try equal(@as(f32, 0), pair[0]);
}
