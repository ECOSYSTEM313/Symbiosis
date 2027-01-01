//! Exercise the integrated rack path. Card tests separately measure the
//! frequencies of the two oscillator cores and isolation of each local VCA.
const std = @import("std");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const Ion = Module.IonP8;
const P = Ion.P;
const Programs = Ion.Patches;
const a = std.testing.allocator;
const eq = std.testing.expectEqual;
const expect = std.testing.expect;
const Rig = struct {
    m: *Module,
    in: *Module.Inputs,
    events: sig.Notes = .{},
    ctx: sig.Context = .{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block },
    fn init(r: *Rig) !void {
        const m = try Module.create(a, .ion_p8, 42, 48000);
        errdefer m.release();
        r.* = .{ .m = m, .in = try a.create(Module.Inputs) };
        r.in.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        r.in.notes[0] = &r.events;
    }
    fn deinit(r: *Rig) void {
        r.m.release();
        a.destroy(r.in);
    }
    fn note(r: *Rig, pitch: u7, frame: usize, on: bool) void {
        std.debug.assert(r.events.push(.{ .pitch = pitch, .frame = @intCast(frame), .on = on, .velocity = if (on) 102 else 0, .lane = 0, .drum = false }));
    }
    fn block(r: *Rig) void {
        r.m.process(r.in, &r.ctx, 0, sig.block);
        r.events.clear();
        r.in.rewired = false;
        r.ctx.position += r.ctx.increment * sig.block;
    }
    fn check(r: *Rig, frames: usize) !f32 {
        var peak: f32 = 0;
        for (0..(frames + sig.block - 1) / sig.block) |_| {
            r.block();
            for (r.m.out[0].audio.data[0][0..sig.block]) |s| {
                try expect(std.math.isFinite(s[0]) and std.math.isFinite(s[1]));
                peak = @max(peak, @abs(s[0]), @abs(s[1]));
            }
        }
        try expect(peak <= 1);
        return peak;
    }
    fn count(r: *Rig) u32 {
        return r.m.state.ion_p8.display.count.load(.acquire);
    }
};
test "Ion P8 eight voices steal the oldest, recall held keys, resize and release" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const s = r.m.state.ion_p8;
    r.m.set(P.env(0) + 5, 2);
    for (0..8) |i| r.note(@intCast(50 + i), 0, true);
    try expect(try r.check(2048) > 0.001);
    try eq(8, r.count());
    for (0..8) |i| try eq(50 + i, s.display.notes[i].load(.acquire));
    r.note(71, 3, true);
    r.block();
    try eq(71, s.display.notes[0].load(.acquire));
    r.note(71, 0, false);
    r.block();
    try eq(50, s.display.notes[0].load(.acquire));
    r.m.set(P.ix(.voices), 3);
    r.block();
    try eq(3, r.count());
    for (0..3) |i| try eq(55 + i, s.display.notes[i].load(.acquire));
    r.m.set(P.ix(.voices), 8);
    r.m.set(P.ix(.assign), @backingInt(P.Assign.unison));
    r.block();
    try eq(8, r.count());
    for (&s.display.notes) |*note| try eq(57, note.load(.acquire));
    r.m.set(P.ix(.assign), @backingInt(P.Assign.poly));
    r.block();
    try eq(8, r.count());
    for (0..8) |i| r.note(@intCast(50 + i), 0, false);
    _ = try r.check(512);
    try eq(0, r.count());
}
test "Ion P8 first note is sample accurate, works after a split, and rewiring clears audio" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.note(60, 11, true);
    r.m.process(r.in, &r.ctx, 0, 7);
    r.m.process(r.in, &r.ctx, 7, sig.block);
    for (r.m.out[0].audio.data[0][0..11]) |sample| try eq(sig.both(0), sample);
    try eq(1, r.count());
    r.events.clear();
    try expect(try r.check(1400) > 0.01);
    r.in.rewired = true;
    try eq(0, try r.check(512));
    try eq(0, r.count());
}
test "Ion P8 each expander sounds alone with its primary at zero" {
    for (0..4) |i| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        Programs.apply(r.m, 15);
        r.m.set(P.osc(0) + 4, 0);
        r.note(57, 0, true);
        try eq(0, try r.check(512));
        r.m.set(P.pair(i) + 4, 80);
        try expect(try r.check(1700) > 0.02);
        r.m.set(P.pair(i) + 4, 0);
        _ = try r.check(13000);
        try expect(try r.check(512) < 0.001);
    }
}
test "Ion P8 rotate selects whole cards, legato retains the contour and the last key returns" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const s = r.m.state.ion_p8;
    r.m.set(P.ix(.assign), @backingInt(P.Assign.rotate));
    for (0..5) |i| {
        r.note(@intCast(50 + i), 0, true);
        r.block();
        try eq(i % 4, s.voices[i].selected);
    }
    r.m.set(P.ix(.assign), @backingInt(P.Assign.legato));
    r.m.set(P.env(0) + 1, 100);
    _ = try r.check(2400);
    const before = s.voices[0].envelope;
    r.note(64, 1, true);
    r.block();
    try eq(1, r.count());
    try expect(s.voices[0].envelope >= before);
    r.note(64, 0, false);
    r.block();
    try eq(54, s.display.notes[0].load(.acquire));
    try expect(s.voices[0].envelope >= before);
}
test "Ion P8 last matrix route takes motion and CV to the expander without touching the base control" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const m = r.m;
    Programs.apply(m, 15);
    m.set(P.osc(0) + 4, 0);
    m.set(P.step(0, 0), 88);
    const last = P.route(P.slots - 1);
    m.set(last, @backingInt(P.Source.motion_a));
    m.set(last + 1, @backingInt(P.Dest.second_level4));
    m.set(last + 2, 100);
    r.note(67, 0, true);
    try expect(try r.check(900) > 0.02);
    try std.testing.expectApproxEqAbs(@as(f32, 0.88), m.out[3].cv.data[0][1], 0.0001);
    try eq(0, m.get(P.pair(3) + 4));
    m.set(last, @backingInt(P.Source.cv1));
    r.in.count[3] = 1;
    @memset(&r.in.values[3][0], sig.both(0.8));
    try expect(try r.check(900) > 0.02);
    try eq(0, m.get(P.pair(3) + 4));
}
test "Ion P8 all factory programs sound, load cleanly and preserve edits in a project" {
    const Project = @import("../app/project.zig");
    const s = try Project.load(std.testing.io, a, 48000, "Docs/IonP8/Ion P8.symbiosis");
    defer s.destroy();
    const m = s.patch.find(3).?;
    try eq(0, Programs.match(m).?);
    for (0..Programs.names.len) |i| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        Programs.apply(r.m, i);
        try eq(i, Programs.match(r.m).?);
        r.note(60, 0, true);
        try expect(try r.check(6000) > 0.0001);
    }
    Programs.apply(m, 8);
    m.set(P.pair(3) + 4, 91);
    m.set(P.step(3, 15) + 1, 27);
    m.set(P.route(63) + 2, -54);
    try expect(Programs.match(m) == null);
    var draft = try Project.Draft.init(a, s);
    defer draft.deinit();
    const text = try draft.text(a);
    defer a.free(text);
    const copy = try Project.read(a, 44100, text);
    defer copy.destroy();
    const other = copy.patch.find(m.id).?;
    for (0..P.count) |i| try eq(m.get(i), other.get(i));
    Programs.apply(other, 0);
    try eq(0, Programs.match(other).?);
}
