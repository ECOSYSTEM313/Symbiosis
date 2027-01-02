//! The Homing Pigeons of a song: which MIDI device each of them flies to, and how long
//! the way is. The device goes by its name, so that it is found again after it was
//! unplugged, or on another computer that has the same one.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const Pigeon = Module.Pigeon;

/// Main thread, again and again: tells each of them where its device is by now, and how
/// long its sound takes. The answer has one bit for every output that one of them plays.
pub fn tend(s: *Session) u32 {
    var all: u32 = 0;
    const saves = s.engine.lead.load(.monotonic);
    const round: u32 = if (s.engine.inlet) |x| blk: {
        const delay = x.delay.load(.acquire);
        // The device takes the notes along when they are heard, and not when they
        // leave the converter, so only the way back counts.
        break :blk if (delay == 0) 0 else @max(1, (delay + x.inward.load(.monotonic)) -| saves);
    } else 0;
    const both_ways: u32 = if (s.engine.inlet) |x| blk: {
        const frames = x.delay.load(.acquire);
        break :blk if (frames == 0) 0 else frames +| x.converters.load(.monotonic);
    } else 0;
    for (s.patch.modules.items) |m| if (m.kind == .send_return) {
        m.state.send_return.trip.store(both_ways, .monotonic);
    } else if (m.kind == .pigeon) {
        const p = m.state.pigeon;
        const port = portOf(s, &p.name);
        var target = port orelse Pigeon.nobody;
        if (port) |i| if (p.widget_name.len != 0) {
            if (@import("analog_synth.zig").identify(p.widget_name.text())) |model| {
                // Keep the original port claimed to prevent general MIDI thru.
                if (model.ambiguous(s, i)) target = Pigeon.nobody;
            }
        };
        p.port.store(target, .release);
        p.lead.store(saves, .monotonic);
        p.trip.store(if (Pigeon.way(m) == null) 0 else round, .monotonic);
        if (port) |i| all |= @as(u32, 1) << @intCast(i);
    };
    return all;
}
pub fn portOf(s: *const Session, name: *const Label) ?u8 {
    if (name.len == 0) return null;
    return for (&s.goals, 0..) |*l, i| {
        if (std.mem.eql(u8, l.text(), name.text())) break @intCast(i);
    } else null;
}
/// One of them listens to an input, so that has to be open.
pub fn listens(s: *const Session) bool {
    return for (s.patch.modules.items) |m| {
        if (m.kind == .send_return and m.get(0) != 0 and !m.off.load(.monotonic)) break true;
        if (m.kind == .pigeon and Pigeon.way(m) != null) break true;
    } else false;
}
/// The device before or behind the one that it plays. Beyond the last one comes none.
pub fn next(s: *Session, m: *Module, by: i32) void {
    const p = m.state.pigeon;
    p.name = nextName(s, &p.name, by);
    _ = tend(s);
}
pub fn nextName(s: *const Session, name: *const Label, by: i32) Label {
    var list: [1 + s.goals.len]Label = undefined;
    list[0] = .{};
    var n: usize = 1;
    // One that is not there stands before the first device.
    var now: i32 = if (name.len > 0 and by > 0) 0 else if (name.len > 0) 1 else 0;
    for (&s.goals) |*l| if (l.len > 0) {
        if (std.mem.eql(u8, l.text(), name.text())) now = @intCast(n);
        list[n] = l.*;
        n += 1;
    };
    return list[@intCast(@mod(now + by, @as(i32, @intCast(n))))];
}
test {
    _ = @import("pigeons_tests.zig");
}
/// Milliseconds from a note to its sound, or null as long as nothing comes home.
pub fn trip(m: *const Module) ?f32 {
    const frames = m.late();
    return if (frames == 0) null else @as(f32, @floatFromInt(frames)) / m.rate * 1000;
}
