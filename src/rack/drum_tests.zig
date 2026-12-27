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

test "DRUM CANYON leaves old parameter IDs intact and supports multiple solos and an automated mute" {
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

test "DRUM CANYON live mute and solo fade a playing voice to sleep, then a fresh hit can sound" {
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

test "DRUM CANYON muted and empty pads cannot choke or silence another pad" {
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

test "DRUM CANYON orders a full cable and late strikes across cables with stable ties and split blocks" {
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

test "DRUM CANYON follows a ringing voice through a pad swap during a mute" {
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

test "DRUM CANYON retires an empty sampler on a short audio callback" {
    var r = try Rack.init();
    defer r.deinit();
    r.pads[0] = try Module.create(alloc, .wolf16, 2, 48000);
    try expect(r.pads[0].?.setNamed("SOUND", 8)); // Own sample, none loaded.
    try r.note(0, 36, 0, true);
    r.run(0, 32);
    try expect(!r.awake(0));
}
