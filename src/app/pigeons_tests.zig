//! Tests of the Homing Pigeon with a synth that is only made up. Everything else is as it
//! would be: the messages leave with their times, and the sound comes back by an input.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Inlet = @import("../rack/inlet.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Pigeons = @import("pigeons.zig");
const Midi = @import("midi.zig");
const Module = @import("../rack/module.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

/// One tick of the clock is one frame. A buffer is asked for `ahead` before it is heard,
/// the converters of the input take `inward`, and the synth itself takes `slow`.
const Studio = struct {
    s: *Session,
    inlet: *Inlet,
    now: u64 = 10_000,
    read: u64 = 0,
    slow: u64,
    ahead: u64,
    /// When the synth began and ended to sound.
    turns: [64]struct { at: u64, on: bool } = undefined,
    count: usize = 0,
    late: usize = 0,
    const size = 256;
    const inward = 20;

    fn sounds(x: *const Studio, at: u64) bool {
        var on = false;
        for (x.turns[0..x.count]) |t| {
            if (t.at <= at) on = t.on;
        }
        return on;
    }
    fn render(x: *Studio, out: []sig.Pair) !void {
        // What the input has heard until now.
        while (true) {
            const stamp = 1000 + x.read;
            const here = stamp + size + 30;
            if (here > x.now) break;
            var data: [size]f32 = undefined;
            for (&data, 0..) |*y, i| y.* = if (x.sounds(stamp + i - inward)) 0.5 else 0;
            x.inlet.write(&.{ .run = 1, .frame = 1, .count = 1, .same = true }, stamp, here, &data, 1);
            x.read += size;
        }
        x.s.engine.time = .{ .now = x.now, .heard = x.now + x.ahead, .frame = 1 };
        x.s.engine.render(out);
        while (x.s.engine.outbox.pop()) |m| {
            try expect(m.to == 2);
            const what = m.message[0] & 0xf0;
            if (what != 0x90 and what != 0x80) continue;
            if (m.time < x.now + 1) x.late += 1;
            x.turns[x.count] = .{ .at = m.time + x.slow, .on = what == 0x90 };
            x.count += 1;
        }
        _ = x.s.tend();
        x.now += out.len;
    }
};
test "the sound of a synth outside comes home in time with the rack, whatever the way takes" {
    Inlet.prepare();
    for ([_]u64{ 300, 900 }, [_]i32{ 0, 50 }) |ahead, wait| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const inlet = try alloc.create(Inlet);
        defer alloc.destroy(inlet);
        inlet.* = .{};
        inlet.inward.store(Studio.inward, .monotonic);
        s.engine.inlet = inlet;
        s.goals[2] = .from("Synth");
        const track = s.strips.items[0].module;
        const pigeon = try s.loose(0, .{ .kind = .pigeon }, 2);
        const voices = try s.loose(0, .{ .kind = .voices }, 2);
        // Nothing but these two reach the master.
        while (s.patch.cables.items.len > 0) s.patch.disconnect(s.patch.cables.items[0]);
        try s.patch.connect(track, 0, pigeon, 0);
        try s.patch.connect(track, 0, voices, 0);
        try s.patch.connect(voices, 1, s.out, 0);
        try s.patch.connect(pigeon, 0, s.out, 0);
        s.out.set(0, 50);
        pigeon.state.pigeon.name = .from("Synth");
        _ = pigeon.setNamed("RETURN", 2);
        _ = pigeon.setNamed("DELAY MS", wait);
        try s.engine.publish(&s.patch);
        var x = Studio{ .s = s, .inlet = inlet, .ahead = ahead, .slow = @intCast(@divExact(wait * 48, 10)) };
        var buf: [Studio.size]sig.Pair = undefined;
        for (0..200) |_| try x.render(&buf);
        try expect(pigeon.late() > 0 and s.engine.behind() == pigeon.late());
        // The notes leave early, so that the way is shorter.
        try expect(pigeon.late() < inlet.delay.load(.monotonic) + Studio.inward + @as(u32, @intCast(x.slow)) - @as(u32, @intCast(ahead)) + 256);
        const all = try alloc.alloc(sig.Pair, 100 * Studio.size);
        defer alloc.free(all);
        _ = s.engine.typed.push(.{ .time = x.now, .on = true, .pitch = 60, .velocity = 100 });
        for (0..100) |k| {
            if (k == 50) _ = s.engine.typed.push(.{ .time = x.now, .on = false, .pitch = 60, .velocity = 0 });
            try x.render(all[k * Studio.size ..][0..Studio.size]);
        }
        // The gate makes a half, and the synth a quarter more. Both begin and end together.
        const Edge = struct {
            fn over(y: []const sig.Pair, level: f32) usize {
                return for (y, 0..) |v, i| {
                    if (v[0] > level) break i;
                } else y.len;
            }
            fn under(y: []const sig.Pair, from: usize, level: f32) usize {
                return for (y[from..], from..) |v, i| {
                    if (v[0] < level) break i;
                } else y.len;
            }
        };
        const gate = Edge.over(all, 0.1);
        const both = Edge.over(all, 0.7);
        const ends = Edge.under(all, both, 0.7);
        const over = Edge.under(all, both, 0.2);
        errdefer std.debug.print("begins at {d} and {d}, ends at {d} and {d}\n", .{ gate, both, ends, over });
        try expect(gate < all.len and both < all.len and over < all.len);
        try expect(both - gate <= 1 and over - ends <= 1 and x.late == 0);
        try equal(2, x.count);
    }
}
test "without a way home, notes are heard outside together with the rest" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.goals[2] = .from("Synth");
    const m = try s.load(0, .{ .kind = .pigeon }, null);
    _ = try s.load(s.strips.items.len, .{ .kind = .limiter }, null);
    m.state.pigeon.name = .from("Synth");
    _ = s.tend();
    var buf: [256]sig.Pair = undefined;
    s.engine.time = .{ .now = 1000, .heard = 1700, .frame = 1 };
    s.engine.render(&buf);
    try equal(71, s.engine.behind());
    while (s.engine.outbox.pop()) |_| {}
    _ = s.engine.typed.push(.{ .time = 2000, .on = true, .pitch = 60, .velocity = 100 });
    s.engine.time = .{ .now = 2000, .heard = 2700, .frame = 1 };
    s.engine.render(&buf);
    const got = s.engine.outbox.pop() orelse return error.Silent;
    try equal([3]u8{ 0x90, 60, 100 }, got.message);
    // At the end of the buffer, and so late as the limiter.
    try equal(2700 + 255 + 71, got.time);
}
test "a song keeps the device by its name, and undo knows it" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.goals[0] = .from("Other programs");
    s.goals[4] = .from("Synth");
    const id = (try s.load(0, .{ .kind = .pigeon }, null)).id;
    const p = s.patch.find(id).?.state.pigeon;
    try s.history.mark(s);
    try equal(0, Pigeons.tend(s));
    Pigeons.next(s, s.patch.find(id).?, -1);
    try same("Synth", s.patch.find(id).?.title());
    try equal(1 << 4, Pigeons.tend(s));
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try same("Homing Pigeon", s.patch.find(id).?.title());
    try expect(try s.history.redo(s));
    try same("Synth", p.name.text());
    try expect(!s.listens());
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    const twin = for (again.patch.modules.items) |x| {
        if (x.kind == .pigeon) break x;
    } else return error.Lost;
    try same("Synth", twin.state.pigeon.name.text());
    // Its device is not here, but it is not forgotten.
    try equal(0, Pigeons.tend(again));
    try equal(Module.Pigeon.nobody, twin.state.pigeon.port.load(.monotonic));
    _ = twin.setNamed("RETURN", 1);
    try expect(again.listens());
}
test "a device that a Pigeon plays gets nothing from the other tracks" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try alloc.create(Midi);
    defer alloc.destroy(m);
    m.init(&s.engine);
    m.settle(.out, &.{.{ .endpoint = 20, .unique = 3, .name = .from("Synth") }});
    m.slots.getPtr(.out).items[1].use.notes = true;
    m.slots.getPtr(.out).items[0].use.notes = false;
    m.tell();
    m.outs(&s.goals);
    try same("Synth", s.goals[1].text());
    try expect(s.engine.sending.load(.monotonic));
    try expect(m.claim(2) and !m.claim(2) and m.takes(1));
    try expect(!s.engine.sending.load(.monotonic));
    try equal(false, @as(Midi.Use, @bitCast(m.ports.getPtr(.out)[1].use.load(.monotonic))).notes);
    // The switch itself stays as it was.
    try expect(m.slots.getPtr(.out).items[1].use.notes and m.claim(0) and s.engine.sending.load(.monotonic));
}
