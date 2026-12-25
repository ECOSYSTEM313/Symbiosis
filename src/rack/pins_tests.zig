//! Sounds that do not keep their tempo by themselves, and are pinned to the beats.
const std = @import("std");
const sig = @import("signal.zig");
const Tape = @import("tape.zig");
const Tempo = @import("tempo.zig");
const Pins = Tape.Pins;
const Pin = Pins.Pin;
const Sound = Tape.Sound;
const Pair = sig.Pair;
const Rig = @import("tape_tests.zig").Rig;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const follow = [_]Tape.Warp{ .repitch, .beats, .tones, .texture };

/// Each frame says where it is.
fn ruler(frames: usize) !*Sound {
    const x = try alloc.alloc(Pair, frames);
    for (x, 0..) |*y, i| y.* = sig.both(@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(frames)));
    return .init(alloc, "ruler", 48000, x);
}
/// At 120 beats a minute, a beat has 24000 even frames, and a bar 96000.
const some = [_]Pin{ .{ .frame = 1000, .at = 0 }, .{ .frame = 20_000, .at = 24_000 }, .{ .frame = 61_000, .at = 48_000.5 }, .{ .frame = 61_100, .at = 48_700 }, .{ .frame = 100_000, .at = 96_000 }, .{ .frame = 180_000, .at = 160_000 } };

test "every beat of a clip is at its pin, whatever the tempo, the mode and the direction" {
    const s = try ruler(200_000);
    defer s.release();
    const pins = (try Pins.create(alloc, &some)).?;
    defer pins.release();
    const steps = [_]Tempo.Step{ .{ .at = 700, .bpm = 187 }, .{ .at = 2000, .bpm = 64.5 } };
    for ([_]bool{ false, true }) |turns| for ([_]bool{ false, true }) |back| for (follow) |warp| for ([_]i64{ 0, 1000, 2900, 6000 }) |from| for ([_]usize{ 512, 37 }) |size| {
        var r: Rig = undefined;
        try r.init(if (turns) 120 else 97);
        defer r.deinit();
        if (turns) try r.engine.chart(&steps);
        r.engine.start.store(from, .release);
        const c = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = s, .from = 5000, .tempo = 12000, .pins = pins }), .steps = 26, .warp = warp, .reverse = back };
        r.tape.give(&c);
        var out: [6000]Pair = undefined;
        for (0..12) |_| {
            r.render(&out, size);
            const h = &r.tape.head;
            const tick = @mod(r.engine.position - @as(f64, @floatFromInt(r.tape.origin)), 26 * 240);
            // Backwards it begins at the end of the clip.
            const even = 5000 + (if (back) 26 * 240 - tick else tick) * 25;
            const want = Pins.frameOf(&some, even);
            const is = @as(f64, @floatFromInt(h.base)) + @as(f64, @floatFromInt(h.way)) * h.nominal;
            // Half a frame can be lost where it begins, and one more backwards.
            try near(want, is, 1.6);
            try near(want, c.frameAt(&c.comp.takes[0], 97, if (back) 26 * 240 - tick else tick), 0.001);
            if (warp == .repitch and tick > 60) try near(want, @as(f64, out[out.len - 1][0]) * 200_000, 6);
        }
    };
}
test "without warping, pins say nothing but where the clip begins" {
    const s = try ruler(200_000);
    defer s.release();
    const pins = (try Pins.create(alloc, &some)).?;
    defer pins.release();
    var r: Rig = undefined;
    try r.init(97);
    defer r.deinit();
    r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .from = 24_000, .pins = pins }) });
    var out: [30_000]Pair = undefined;
    r.render(&out, 512);
    for (out[100..], s.frames[20_100..][0 .. out.len - 100]) |a, b| try std.testing.expectEqual(b, a);
}
test "a drummer who rushes and drags is on every beat" {
    var random = std.Random.DefaultPrng.init(5);
    const x = try alloc.alloc(Pair, 48000 * 8);
    @memset(x, sig.both(0));
    // Eighths that come up to a sixteenth too early or too late.
    var pins: [16]Pin = undefined;
    for (&pins, 0..) |*p, k| {
        const at: usize = @intCast(600 + k * 14400 + random.random().uintLessThan(usize, 5000));
        for (x[at..][0..3000], 0..) |*y, i| {
            const n: f32 = @floatFromInt(i);
            y.* = sig.both(0.8 * @cos(n * 0.2) * @exp(-n / 500));
        }
        p.* = .{ .frame = @intCast(at), .at = @floatFromInt(k * 14400) };
    }
    const s = try Sound.init(alloc, "clicks", 48000, x);
    defer s.release();
    const list = (try Pins.create(alloc, &pins)).?;
    defer list.release();
    for ([_]u32{ 80, 100, 125 }) |tempo| for ([_]Tape.Warp{ .beats, .repitch }) |warp| {
        var r: Rig = undefined;
        try r.init(tempo);
        defer r.deinit();
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 10000, .pins = list }), .steps = 32, .warp = warp });
        const out = try alloc.alloc(Pair, 48000 * 4);
        defer alloc.free(out);
        r.render(out, 512);
        const eighth = 48000 * 30 / @as(f32, @floatFromInt(tempo));
        for (0..@min(16, @as(usize, @intFromFloat(@as(f32, @floatFromInt(out.len - 200)) / eighth)))) |k| {
            const at: usize = @intFromFloat(@as(f32, @floatFromInt(k)) * eighth);
            var top: f32 = 0;
            for (out[at..][0..60]) |y| top = @max(top, y[0]);
            errdefer std.debug.print("{t} at {d}: beat {d} has {d}\n", .{ warp, tempo, k, top });
            // The first one fades in, because the sound has begun before it.
            if (k == 0) continue;
            try expect(top > 0.7);
            for (out[at - 300 ..][0..270]) |y| try expect(@abs(y[0]) < 0.12);
        }
    };
}
test "pins make no clicks, and a tone keeps its pitch" {
    const s = try @import("tape_tests.zig").sine(48000, 200_000, 441, 0.5);
    defer s.release();
    const pins = (try Pins.create(alloc, &some)).?;
    defer pins.release();
    for (follow) |warp| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 12000, .pins = pins }), .steps = 26, .warp = warp });
        const out = try alloc.alloc(Pair, 150_000);
        defer alloc.free(out);
        r.render(out, 512);
        var most: f32 = 0;
        var loud: f32 = 0;
        for (out[1..], out[0 .. out.len - 1]) |a, b| {
            most = @max(most, @abs(a[0] - b[0]));
            loud = @max(loud, @abs(a[0]));
        }
        // The steepest place of the tone itself, and as much faster as the fastest stretch.
        try expect(most < 0.5 * 441 * 2 * std.math.pi / 48000.0 * @as(f32, if (warp == .repitch) 1.75 else 1.4));
        try expect(loud < 0.7);
    }
}
