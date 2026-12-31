//! Exercise stage gestures at buffer boundaries and the musical boundaries
//! that fall inside a render call. A tick at 120 BPM spans 25 frames here.
const std = @import("std");
const Engine = @import("engine.zig");
const Meter = @import("meter.zig");
const Tempo = @import("tempo.zig");
const Pair = @import("signal.zig").Pair;
const rigs = @import("timeline_tests.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const per = 25;
const seven_eighths = 7 * 480;

fn render(e: *Engine, frames: usize) void {
    var buffer: [471]Pair = undefined;
    var left = frames;
    while (left > 0) {
        const n = @min(left, buffer.len);
        e.render(buffer[0..n]);
        left -= n;
    }
}

test "scene tempo lands with both grid tracks in 7/8 even when the downbeat falls between samples" {
    const notes = try rigs.Notes.make(.{ .id = 9, .sequencer = false, .steps = 16 });
    defer rigs.Notes.drop(notes);
    try expect(notes.clip.add(.{ .start = 0, .length = 120, .pitch = 68, .velocity = 100, .lane = 0 }));
    var meters = Meter{};
    try meters.set(0, 5);
    const seconds = @as(f64, seven_eighths) / (137 * Tempo.unit);
    const first: usize = @intFromFloat(@ceil(seconds * 48000));
    for ([_]usize{ 64, 471, 1024 }) |size| {
        var r: rigs.Rig = undefined;
        try r.init(120);
        defer r.deinit();
        const e = &r.engine;
        e.meters.publish(&meters);
        e.sceneTempo(137);
        try equal(137, e.speed());
        r.follow();
        try r.go(1000, size);
        e.sceneTempo(90);
        e.sceneTempo(81.45);
        r.track.state.track.queued.store(notes.clip.id, .release);
        r.track.state.track.exchange.publish(&notes.clip);
        r.tape.state.tape.give(&.{ .id = 10 });
        try r.go(first - 1001, size);
        try equal(137, e.speed());
        try r.go(1001, size);
        try near(81.45, e.speed(), 1e-6);
        try equal(9, r.track.state.track.current.load(.monotonic));
        try equal(10, r.tape.state.tape.current.load(.monotonic));
        var room: [4]i64 = undefined;
        try std.testing.expectEqualSlices(i64, &.{@intCast(first)}, r.starts(68, &room));
        const elapsed = @as(f64, @floatFromInt(r.done)) / 48000 - seconds;
        try near(seven_eighths + elapsed * Tempo.unit * 81.45, e.place().?, 1e-5);
    }
}

test "scene tempo follows a short loop and can be cancelled by another scene, a manual edit or stop" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.sceneTempo(120);
    e.loop.store(@bitCast(Engine.Loop{ .from = 120, .to = 480 }), .release);
    e.perform(true);
    render(&e, 64);
    e.sceneTempo(140);
    e.sceneTempo(null);
    render(&e, 480 * per);
    try equal(120, e.speed());
    e.sceneTempo(150);
    const queued = e.tempo.state.load(.acquire);
    e.tempo.store(100, .release);
    try expect(!e.tempo.apply(queued));
    render(&e, 360 * 30);
    try equal(100, e.speed());
    e.sceneTempo(80);
    render(&e, 360 * 30);
    try equal(80, e.speed());
    e.sceneTempo(145);
    e.perform(false);
    render(&e, 64);
    e.perform(true);
    render(&e, 64);
    try equal(80, e.speed());
}

test "scene tempo yields to external clocks, stage sections and the timeline tempo map" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.sceneTempo(120);
    var host = Engine.Host{};
    e.host = &host;
    e.sceneTempo(130);
    e.host = null;
    e.follow.store(true, .release);
    e.sceneTempo(131);
    e.follow.store(false, .release);
    try e.enableSynq(true);
    e.sceneTempo(132);
    try e.enableSynq(false);
    try equal(120, e.speed());
    e.perform(true);
    render(&e, 64);
    e.sceneTempo(132);
    try e.chart(&.{.{ .at = 960, .bpm = 70 }});
    e.sceneTempo(133);
    render(&e, 64000);
    try equal(70, e.speed());
    try e.chart(&.{});
    e.sceneTempo(134);
    e.launchSection(.{ .id = 1, .from = 0, .to = 960 });
    e.sceneTempo(135);
    render(&e, 96000);
    e.sceneTempo(136);
    render(&e, 96000);
    try equal(120, e.speed());
}

test "stage transport counts the preceding bar in 7/8 and starts at the chosen marker" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.start.store(240, .release);
    e.hop.store(960, .release);
    var meters = Meter{};
    try meters.set(0, 5);
    e.meters.publish(&meters);
    e.launchSection(.{ .id = 3, .from = seven_eighths, .to = 2 * seven_eighths, .count = 1 });
    try expect(e.playing.load(.acquire));
    try equal(-1, e.hop.load(.acquire));
    render(&e, seven_eighths * per);
    try equal(null, e.place());
    try equal(0, e.on_stage.load(.acquire));
    try equal(3, e.queued_section.load(.acquire));
    render(&e, per);
    try equal(0, e.click.left.load(.acquire));
    try equal(3, e.on_stage.load(.acquire));
    try equal(0, e.queued_section.load(.acquire));
    try near(seven_eighths + 1, e.place().?, 1e-6);
    try equal(240, e.start.load(.acquire));
}

test "stage transport jumps on the next downbeat through a tempo ramp without counting again" {
    const steps = [_]Tempo.Step{.{ .at = seven_eighths, .bpm = 85, .ramp = true }};
    const course = Tempo.Course{ .base = 120, .steps = &steps };
    const seconds = course.seconds(0, seven_eighths);
    const edge: usize = @intFromFloat(@ceil(48000 * seconds));
    const dest = 3 * seven_eighths;
    var meters = Meter{};
    try meters.set(0, 5);
    const notes = try rigs.Notes.make(.{ .sequencer = false, .steps = 16 });
    defer rigs.Notes.drop(notes);
    try expect(notes.clip.add(.{ .start = 0, .length = 120, .pitch = 60, .velocity = 100, .lane = 0 }));
    for ([_]usize{ 64, 471, 1024 }) |size| {
        var r: rigs.Rig = undefined;
        try r.init(120);
        defer r.deinit();
        const e = &r.engine;
        e.meters.publish(&meters);
        try e.chart(&steps);
        try r.line(rigs.Notes, &.{.{ notes, dest, dest + 960, 0, 1 }});
        r.follow();
        e.launchSection(.{ .id = 1, .from = 0, .to = seven_eighths * 2 });
        try r.go(1000, size);
        e.backup.store((@as(u64, 1) << 32) | 9, .release);
        e.launchSection(.{ .id = 2, .from = 0, .to = 960 });
        e.launchSection(.{ .id = 3, .from = dest, .to = dest + 960, .count = 2 });
        try r.go(edge - 1001, size);
        try equal(1, e.on_stage.load(.acquire));
        try equal(3, e.queued_section.load(.acquire));
        try r.go(1001, size);
        var room: [4]i64 = undefined;
        try std.testing.expectEqualSlices(i64, &.{@intCast(edge)}, r.starts(60, &room));
        try equal(3, e.on_stage.load(.acquire));
        try equal(0, e.queued_section.load(.acquire));
        try equal(0, e.backup.load(.acquire));
        try equal(0, e.click.left.load(.acquire));
        const elapsed = @as(f64, @floatFromInt(r.done)) / 48000 - seconds;
        try near(course.later(dest, elapsed), e.place().?, 1e-5);
    }
}

test "stage transport stops inside a callback and a queued launch takes priority over the stop" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    const first = Engine.Section{ .id = 6, .from = 480, .to = 960, .stop = true };
    e.launchSection(first);
    render(&e, 480 * per - 1);
    try equal(6, e.on_stage.load(.acquire));
    e.backup.store((@as(u64, 6) << 32) | 2, .release);
    render(&e, 471);
    try expect(!e.playing.load(.acquire));
    try equal(null, e.where());
    try equal(0, e.on_stage.load(.acquire));
    try equal(0, e.backup.load(.acquire));
    e.launchSection(first);
    render(&e, 120 * per);
    e.launchSection(.{ .id = 7, .from = 4800, .to = 5760 });
    render(&e, (360 + 10) * per);
    try expect(e.playing.load(.acquire));
    try equal(7, e.on_stage.load(.acquire));
    try near(4810, e.place().?, 1e-6);
}

test "stage transport release cancels a pending launch and restores the ordinary timeline loop" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    const normal = Engine.Loop{ .from = 480, .to = 2400 };
    e.loop.store(@bitCast(normal), .release);
    e.launchSection(.{ .id = 1, .from = 960, .to = 1440 });
    render(&e, (2 * 480 + 240) * per);
    try near(1200, e.place().?, 1e-6);
    try near(2160, e.where().?, 1e-6);
    e.launchSection(.{ .id = 2, .from = 3840, .to = 4800 });
    render(&e, 10 * per);
    e.releaseSection();
    render(&e, (2400 - 1210 + 120) * per);
    try near(600, e.place().?, 1e-6);
    try equal(0, e.on_stage.load(.acquire));
    try equal(0, e.queued_section.load(.acquire));
    try equal(normal, @as(Engine.Loop, @bitCast(e.loop.load(.acquire))));
}

test "stage transport stop before the first render cancels the count-in on ordinary play" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.start.store(960, .release);
    e.launchSection(.{ .id = 1, .from = 3840, .to = 7680, .count = 1 });
    e.perform(false);
    render(&e, 64);
    e.perform(true);
    render(&e, per);
    try equal(0, e.click.left.load(.acquire));
    try equal(0, e.on_stage.load(.acquire));
    try equal(0, e.queued_section.load(.acquire));
    try near(961, e.place().?, 1e-6);
}

test "stage transport accepts a launch on the first frame past the stop boundary" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.launchSection(.{ .id = 4, .from = 0, .to = 960, .stop = true });
    render(&e, 960 * per);
    // No callback has yet rendered the boundary frame.
    e.launchSection(.{ .id = 8, .from = 3840 });
    render(&e, per);
    try expect(e.playing.load(.acquire));
    try equal(8, e.on_stage.load(.acquire));
    try equal(0, e.queued_section.load(.acquire));
    try near(3841, e.place().?, 1e-6);
}

test "stage transport forgets queued launches after a stop from another clock" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.start.store(480, .release);
    e.perform(true);
    render(&e, per);
    e.launchSection(.{ .id = 2, .from = 7680 });
    // A local stop from another part of the app can precede the next callback.
    e.playing.store(false, .release);
    render(&e, per);
    try equal(0, e.queued_section.load(.acquire));
    e.perform(true);
    render(&e, per);
    try equal(0, e.on_stage.load(.acquire));
    try near(481, e.place().?, 1e-6);
}

test "stage transport plays nothing else if it stops halfway through a launch" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.launchSection(.{ .id = 4, .from = 0, .to = 960, .stop = true });
    render(&e, 960 * per);
    // The main thread has said which section, but has not handed it over.
    e.queued_section.store(8, .release);
    render(&e, 4 * per);
    try expect(!e.playing.load(.acquire));
    try equal(null, e.place());
    e.sections.publish(&.{ .id = 8, .from = 3840 });
    e.perform(true);
    render(&e, per);
    try equal(8, e.on_stage.load(.acquire));
    try near(3841, e.place().?, 1e-6);
}

test "stage transport keeps a launch that arrives while the callback reaches the stop" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.launchSection(.{ .id = 4, .from = 0, .to = 960, .stop = true });
    render(&e, 960 * per);
    // The callback has looked for launches already when somebody presses the key.
    const x = &e.transport;
    try expect(x.begin(&e));
    e.launchSection(.{ .id = 8, .from = 3840 });
    var ctx = @import("signal.zig").Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = e.position, .increment = 0.04, .frames = 64 };
    x.block(&e, &ctx, 0, true);
    try expect(!ctx.playing);
    render(&e, per);
    try expect(e.playing.load(.acquire));
    try equal(8, e.on_stage.load(.acquire));
    try equal(0, e.queued_section.load(.acquire));
    try near(3841, e.place().?, 1e-6);
}

/// Stands for the audio thread, as fast as it can.
const Callback = struct {
    e: *Engine,
    over: std.atomic.Value(bool) = .init(false),
    fn run(c: *Callback) void {
        while (!c.over.load(.acquire)) render(c.e, 64);
    }
};
// Two real threads. Without care about one launch in thirty is lost here.
test "stage transport loses no launch that meets the end of a section" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    var c = Callback{ .e = &e };
    const thread = try std.Thread.spawn(.{}, Callback.run, .{&c});
    defer thread.join();
    defer c.over.store(true, .release);
    var prng = std.Random.DefaultPrng.init(1);
    const io = std.testing.io;
    for (0..2000) |i| {
        const id: u32 = @intCast(2 * i + 1);
        e.launchSection(.{ .id = id, .from = 0, .to = 960, .stop = true });
        // It may be over before this thread gets to look, and then the song stands still.
        const since = std.Io.Clock.awake.now(io).nanoseconds;
        while (e.on_stage.load(.acquire) != id and e.playing.load(.acquire)) {
            if (std.Io.Clock.awake.now(io).nanoseconds - since > 5 * std.time.ns_per_s) return error.LaunchLost;
            std.atomic.spinLoopHint();
        }
        // Right around the moment at which it stops.
        const late = 954 + @as(f64, @floatFromInt(i % 6));
        while (e.playing.load(.acquire) and (e.place() orelse 960) < late) std.atomic.spinLoopHint();
        for (0..prng.random().uintLessThan(usize, 60)) |_| std.atomic.spinLoopHint();
        e.launchSection(.{ .id = id + 1, .from = 3840 });
        var waits: usize = 0;
        while (e.on_stage.load(.acquire) != id + 1) : (waits += 1) {
            if (waits > 5_000) return error.LaunchLost;
            if (waits > 1000) try io.sleep(.fromMilliseconds(1), .awake) else std.atomic.spinLoopHint();
        }
        e.perform(false);
        while (e.where() != null) std.atomic.spinLoopHint();
    }
}
test "a section launched in the moment in which the song stops is not thrown away with the old ones" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    defer e.deinit();
    e.tempo.store(120, .release);
    e.launchSection(.{ .id = 1, .from = 0, .to = 3840 });
    render(&e, 64);
    try std.testing.expectEqual(1, e.on_stage.load(.acquire));
    // Stop, and at once the next launch. The audio thread has only seen the first.
    e.perform(false);
    const next = Engine.Section{ .id = 2, .from = 960, .count = 0, .restart = true };
    e.queued_section.store(2, .release);
    e.sections.publish(&next);
    render(&e, 64);
    try std.testing.expectEqual(2, e.queued_section.load(.acquire));
    e.perform(true);
    render(&e, 64);
    try std.testing.expectEqual(2, e.on_stage.load(.acquire));
    try std.testing.expect(e.place().? >= 960 and e.place().? < 1000);
    // What was only waiting for its bar as somebody else stopped the song is over.
    e.launchSection(.{ .id = 3, .from = 0 });
    e.playing.store(false, .release);
    render(&e, 64);
    try std.testing.expectEqual(0, e.queued_section.load(.acquire));
    e.perform(true);
    render(&e, 64);
    try std.testing.expectEqual(0, e.on_stage.load(.acquire));
    // And whoever stops it after such a launch has the last word.
    e.perform(false);
    e.sections.publish(&next);
    render(&e, 64);
    e.perform(false);
    e.playing.store(true, .release);
    render(&e, 64);
    try std.testing.expectEqual(0, e.on_stage.load(.acquire));
}
