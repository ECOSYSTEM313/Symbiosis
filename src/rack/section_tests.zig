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
