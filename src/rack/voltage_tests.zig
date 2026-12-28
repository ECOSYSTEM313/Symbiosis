//! Exercise the private CV buses without opening any audio device.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Engine = @import("engine.zig");
const Tempo = @import("tempo.zig");
const parts = @import("tests.zig");
const Project = @import("../app/project.zig");
const Session = @import("../app/session.zig");
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const Capture = struct {
    sides: sig.Sides = .{ .count = 8 },
    cv: sig.Voltage = .{},

    fn create() !*Capture {
        const c = try alloc.create(Capture);
        c.* = .{};
        c.sides.cv = &c.cv;
        return c;
    }
};

test "CV Out converts a selected pitch, gate and modulation voice with no audio or feedback path" {
    const c = try Capture.create();
    defer alloc.destroy(c);
    const h = try alloc.create(parts.Hand);
    defer alloc.destroy(h);
    h.in.count = @splat(2);
    for (0..3) |k| h.hold(k, 0, 0.125);
    h.hold(0, 1, 0.75); // A4, or 21 semitones above a C3 root.
    h.hold(1, 1, 0.5);
    h.hold(2, 1, -0.8);
    h.in.values[1][1][3] = sig.both(0.49);
    h.in.values[0][1][5] = sig.both(std.math.inf(f32));
    const ctx = sig.Context{ .playing = true, .jump = true, .rate = 48000, .tempo = 120, .increment = 0.04, .position = 0, .frames = 8, .sides = &c.sides };
    const m = try Module.create(alloc, .cv_out, 1, 48000);
    defer m.release();
    try equal(0, m.out.len);
    m.set(2, 2);
    m.set(3, 48);
    c.sides.begin(21);
    c.sides.at = 13;
    for (0..3) |k| {
        m.set(0, @intCast(5 + k));
        m.set(1, @intCast(k));
        m.process(&h.in, &ctx, 0, 8);
        m.finish(8);
    }
    for (c.cv.active[0..13]) |mask| try equal(0, mask);
    for (13..21) |i| {
        try equal(@as(u8, if (i == 18) 0xc0 else 0xe0), c.cv.active[i]);
        try equal(@as(u8, if (i == 18) 0 else 0x20), c.cv.pitch[i]);
        if (i != 18) try equal(1.75, c.cv.volts[5][i]);
        try equal(@as(f32, if (i == 16) 0 else 5), c.cv.volts[6][i]);
        try equal(-4, c.cv.volts[7][i]);
    }
    try equal(0, c.sides.used);
    // Several modules assigned to H must never sum. Even a third stays muted.
    for (0..2) |_| {
        m.process(&h.in, &ctx, 0, 8);
        try equal(0x60, c.cv.active[13]);
        try equal(0x20, c.cv.pitch[13]);
    }
    m.set(0, 5);
    m.process(&h.in, &ctx, 0, 8);
    try equal(0, c.cv.pitch[13]);
    c.sides.begin(8);
    m.set(2, 3);
    m.process(&h.in, &ctx, 0, 8);
    for (c.cv.active[0..8]) |mask| try equal(0, mask);
}

test "CV Out clock edges match fractional pulses through a tempo ramp independently of the callback size" {
    const c = try Capture.create();
    defer alloc.destroy(c);
    const steps = [_]Tempo.Step{.{ .at = 960, .bpm = 170, .ramp = true }};
    const course = Tempo.Course{ .base = 110, .steps = &steps };
    const rate = 48000;
    const last: usize = @intFromFloat(@ceil(rate * course.seconds(0, 960)));
    for ([_]usize{ 1, 7, 48 }) |ppqn| {
        for ([_]usize{ 63, 471, 1024 }) |size| {
            var r = parts.Rig.init(rate);
            defer r.deinit();
            const clock = try r.patch.add(.cv_out);
            clock.set(1, 3);
            clock.set(5, @intCast(ppqn));
            r.engine.tempo.store(110, .monotonic);
            r.engine.sides = &c.sides;
            try r.engine.chart(&steps);
            try r.engine.publish(&r.patch);
            r.engine.perform(true);
            var frames: [1024]sig.Pair = undefined;
            var done: usize = 0;
            var on = false;
            var count: usize = 0;
            while (done < last) : (done += size) {
                const n = @min(size, last - done);
                r.engine.render(frames[0..n]);
                for (0..n) |i| {
                    try equal(1, c.cv.active[i]);
                    try equal(sig.both(0), frames[i]);
                    const high = c.cv.volts[0][i] > 0;
                    if (high and !on) {
                        const tick = @as(f64, @floatFromInt(count * 960)) / @as(f64, @floatFromInt(ppqn));
                        const edge: usize = @intFromFloat(@ceil(rate * course.seconds(0, tick)));
                        try equal(edge, done + i);
                        count += 1;
                    }
                    on = high;
                }
            }
            try equal(ppqn, count);
        }
    }
}

test "CV Out resets at launch and loop boundaries and releases every bus on stop" {
    const c = try Capture.create();
    defer alloc.destroy(c);
    var r = parts.Rig.init(48000);
    defer r.deinit();
    const run = try r.patch.add(.cv_out);
    run.set(1, 4);
    run.set(4, 70);
    const reset = try r.patch.add(.cv_out);
    reset.set(0, 1);
    reset.set(1, 5);
    try r.engine.publish(&r.patch);
    r.engine.sides = &c.sides;
    r.engine.tempo.store(120, .monotonic);
    const loop = Engine.Loop{ .from = 0, .to = 120 };
    r.engine.loop.store(@bitCast(loop), .release);
    r.engine.perform(true);
    var frames: [3361]sig.Pair = undefined;
    r.engine.render(&frames);
    for (0..frames.len) |i| {
        try equal(3, c.cv.active[i]);
        try equal(7, c.cv.volts[0][i]);
        try equal(@as(f32, if (i % 3000 < 240) 5 else 0), c.cv.volts[1][i]);
    }
    r.engine.perform(false);
    r.engine.render(&frames);
    for (c.cv.active[0..frames.len]) |mask| try equal(0, mask);
}

test "CV Out native project restores logical routing and keeps a silent legacy audio route even in an offline copy" {
    const c = try Capture.create();
    defer alloc.destroy(c);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const control = try s.load(0, .{ .kind = .cv_out }, null);
    control.set(0, 4);
    control.set(1, 4);
    control.set(4, 61);
    const legacy = try s.load(0, .{ .kind = .outward }, null);
    legacy.set(0, 3);
    const mod = try s.load(0, .{ .kind = .lfo }, null);
    for ([_]u8{ 1, 2 }) |jack| try s.connect(.{ .from = mod.id, .output = 0, .to = legacy.id, .input = jack });
    try s.connect(.{ .from = mod.id, .output = 0, .to = control.id, .input = 2 });
    try std.testing.expectError(error.NoSuchPort, s.patch.connect(control, 0, s.out, 0));
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const reopened = try Project.read(alloc, 48000, data);
    defer reopened.destroy();
    const bounce = try Project.fork(alloc, reopened, 44100);
    defer bounce.destroy();
    for ([_]*Session{ reopened, bounce }) |song| {
        const m = song.patch.find(control.id).?;
        try equal(Module.Kind.cv_out, m.kind);
        try equal(4, m.get(0));
        try equal(4, m.get(1));
        try equal(61, m.get(4));
        try equal(s.patch.cables.items.len, song.patch.cables.items.len);
        song.engine.sides = &c.sides;
        song.engine.perform(true);
        var audio: [413]sig.Pair = undefined;
        song.engine.render(&audio);
        for (c.cv.active[0..audio.len]) |mask| try equal(@as(u8, if (song == reopened) 16 else 0), mask);
        for (c.sides.of(3).?) |sample| try equal(sig.both(0), sample);
    }
}
