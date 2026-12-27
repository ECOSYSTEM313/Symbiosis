const std = @import("std");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Pigeon = @import("pigeon.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

/// A track whose notes fly to the device at port 3, on channel 5.
const Rig = struct {
    engine: Engine,
    patch: Patch,
    m: *Module = undefined,
    fn init(r: *Rig) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        const track = try r.patch.add(.track);
        r.m = try r.patch.add(.pigeon);
        const out = try r.patch.add(.out);
        try r.patch.connect(track, 0, r.m, 0);
        try r.patch.connect(r.m, 0, out, 0);
        r.m.state.pigeon.port.store(3, .release);
        try expect(r.m.setNamed("CHANNEL", 4));
        try r.engine.publish(&r.patch);
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    fn run(r: *Rig) void {
        var buf: [64]sig.Pair = undefined;
        r.engine.render(&buf);
    }
    fn key(r: *Rig, on: bool, pitch: u7, velocity: u7) void {
        _ = r.engine.typed.push(.{ .time = 0, .on = on, .pitch = pitch, .velocity = velocity });
    }
    fn move(r: *Rig, number: u8, value: f32, pitch: ?u7) void {
        _ = r.engine.typed.push(.{ .time = 0, .move = .{ .number = number, .value = value, .pitch = pitch } });
    }
    /// All that has been said since the last time, and nothing else.
    fn said(r: *Rig, port: u8, want: []const [3]u8) !void {
        for (want) |x| {
            const got = r.engine.outbox.pop() orelse return error.Silent;
            try equal(x, got.message);
            try equal(port, got.to);
        }
        try equal(null, r.engine.outbox.pop());
    }
};
test "notes fly to one device on one channel, though no other device listens" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.run();
    r.key(true, 60, 100);
    r.run();
    try r.said(3, &.{.{ 0x94, 60, 100 }});
    r.move(midi.bend, 1, null);
    r.move(midi.pressure, 1, 60);
    r.run();
    try r.said(3, &.{ .{ 0xe4, 127, 127 }, .{ 0xa4, 60, 127 } });
    // It is there already.
    r.move(midi.bend, 1, null);
    r.run();
    try r.said(3, &.{});
    r.key(false, 60, 0);
    r.run();
    try r.said(3, &.{.{ 0x84, 60, 64 }});
}
test "a key ends where it began, whatever is turned or taken away meanwhile" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.key(true, 60, 100);
    r.run();
    r.move(midi.modulation, 1, null);
    r.run();
    while (r.engine.outbox.pop()) |_| {}
    _ = r.m.setNamed("CHANNEL", 8);
    r.run();
    try r.said(3, &.{ .{ 0x84, 60, 64 }, .{ 0xb4, 121, 0 } });
    r.key(false, 60, 0);
    r.key(true, 62, 90);
    r.run();
    try r.said(3, &.{.{ 0x98, 62, 90 }});
    // Another device.
    r.m.state.pigeon.port.store(7, .release);
    r.run();
    try r.said(3, &.{.{ 0x88, 62, 64 }});
    r.key(true, 64, 90);
    r.run();
    try r.said(7, &.{.{ 0x98, 64, 90 }});
    // The module goes, and so does the note.
    r.patch.remove(r.m.id);
    try r.engine.publish(&r.patch);
    r.run();
    try r.said(7, &.{.{ 0x88, 64, 64 }});
}
test "it asks for a bank and a program before the first note, and again on another device" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    _ = r.m.setNamed("BANK", 3);
    r.run();
    // A bank alone says nothing.
    try r.said(3, &.{});
    _ = r.m.setNamed("PROGRAM", 12);
    r.key(true, 60, 100);
    r.run();
    const program = [_][3]u8{ .{ 0xb4, 0, 2 }, .{ 0xb4, 32, 0 }, .{ 0xc4, 11, 0 } };
    try r.said(3, &(program ++ .{[3]u8{ 0x94, 60, 100 }}));
    r.key(false, 60, 0);
    r.run();
    try r.said(3, &.{.{ 0x84, 60, 64 }});
    r.m.state.pigeon.port.store(Pigeon.nobody, .release);
    r.run();
    r.m.state.pigeon.port.store(3, .release);
    r.run();
    try r.said(3, &program);
}
test "expressive keys keep their channels, or share one and still press each by itself" {
    for ([_]bool{ true, false }) |apart| {
        const m = try Module.create(alloc, .pigeon, 1, 48000);
        defer m.release();
        const p = m.state.pigeon;
        p.port.store(1, .release);
        _ = m.setNamed("CHANNEL", if (apart) 16 else 0);
        var notes = sig.Notes{};
        const members = [_]midi.Mpe.Member{ .{ .id = 5, .channel = 2 }, .{ .id = 6, .channel = 3 } };
        for (members) |x| {
            try expect(notes.push(.{ .member = x, .frame = 9, .on = true, .lane = 0, .pitch = 60, .velocity = 80, .drum = false }));
            try expect(notes.turn(.{ .member = x, .frame = 9, .lane = 0, .number = midi.pressure, .value = 1 }));
            try expect(notes.turn(.{ .member = x, .frame = 9, .lane = 0, .number = midi.bend, .value = 0 }));
        }
        const in = try alloc.create(Module.Inputs);
        defer alloc.destroy(in);
        in.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        in.notes[0] = &notes;
        m.process(in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 }, 0, 64);
        const want: []const [3]u8 = if (apart) &.{
            .{ 0xd2, 127, 0 }, .{ 0xe2, 0, 64 }, .{ 0xd3, 127, 0 }, .{ 0xe3, 0, 64 }, .{ 0x92, 60, 80 }, .{ 0x93, 60, 80 },
        } else &.{ .{ 0x90, 60, 80 }, .{ 0x80, 60, 64 }, .{ 0x90, 60, 80 }, .{ 0xa0, 60, 127 }, .{ 0xa0, 60, 127 } };
        try equal(want.len, p.count);
        for (want, p.said[0..p.count]) |a, b| try equal(a, b.message);
        // The first of the two keys goes up.
        notes.clear();
        try expect(notes.push(.{ .member = members[0], .frame = 0, .on = false, .lane = 0, .pitch = 60, .velocity = 30, .drum = false }));
        m.process(in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 }, 0, 64);
        try equal(@as(usize, if (apart) 1 else 0), p.count);
        if (apart) try equal([3]u8{ 0x82, 60, 30 }, p.said[0].message);
    }
}
