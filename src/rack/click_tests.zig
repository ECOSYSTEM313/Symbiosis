//! The metronome in an engine: its knocks come with the beats of the timeline, and the
//! bars that are counted come before all of it.
const std = @import("std");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Tape = @import("tape.zig");
const rigs = @import("timeline_tests.zig");
const Rig = rigs.Rig;
const Notes = rigs.Notes;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const bar = Track.bar;
/// Frames of a tick.
const per = 25;
const sizes = [_]usize{ 64, 471, 1024 };

/// The ticks at which something begins to be heard after a silence, and whether it is a
/// bar.
const Knock = struct { i64, bool };
fn knocks(r: *const Rig, want: []const Knock) !void {
    var quiet: usize = 1000;
    var n: usize = 0;
    for (r.sound.items, 0..) |x, i| {
        if (@reduce(.And, x == sig.both(0))) {
            quiet += 1;
            continue;
        }
        defer quiet = 0;
        if (quiet < 100) continue;
        // The first frame of a knock is still silent.
        errdefer std.debug.print("{d}: frame {d}, tick {d}\n", .{ n, i - 1, @as(f64, @floatFromInt(i - 1)) / per });
        try expect(n < want.len);
        try equal(want[n][0] * per, @as(i64, @intCast(i)) - 1);
        var peak: f32 = 0;
        for (r.sound.items[i..][0..@min(200, r.sound.items.len - i)]) |y| peak = @max(peak, @abs(y[0]));
        try equal(want[n][1], peak > 0.36);
        n += 1;
    }
    try equal(want.len, n);
}

test "the metronome goes along with the timeline, also where its loop starts over" {
    for (sizes) |size| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        r.engine.click.on.store(true, .release);
        r.loop(1000, 5600);
        try r.go(12_000 * per, size);
        try knocks(&r, &.{
            .{ 0, true },           .{ 960, false },         .{ 1920, false },        .{ 2880, false },
            .{ 3840, true },        .{ 4800, false },
            // The second time around, which begins where 5600 would be.
                   .{ 4600 + 1920, false }, .{ 4600 + 2880, false },
            .{ 4600 + 3840, true }, .{ 4600 + 4800, false }, .{ 9200 + 1920, false },
        });
        // Nothing of it goes on once it is off, or once the song has stopped.
        r.sound.clearRetainingCapacity();
        r.engine.click.on.store(false, .release);
        try r.go(20_000 * per, size);
        try knocks(&r, &.{});
        r.engine.click.on.store(true, .release);
        r.engine.playing.store(false, .release);
        try r.engine.publish(&r.patch);
        var buf: [512]sig.Pair = undefined;
        for (0..200) |_| {
            r.engine.render(&buf);
            for (buf) |x| try equal(sig.both(0), x);
        }
    }
}
test "bars are counted before the song begins, wherever that is" {
    for (sizes) |size| for ([_]bool{ false, true }) |on| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        const notes = try Notes.make(.{ .sequencer = false, .steps = 64 });
        defer Notes.drop(notes);
        try expect(notes.clip.add(.{ .start = 5000, .length = 100, .lane = 0, .pitch = 60, .velocity = 90 }));
        try expect(notes.clip.add(.{ .start = 5760, .length = 100, .lane = 0, .pitch = 61, .velocity = 90 }));
        try r.line(Notes, &.{.{ notes, 0, 4 * bar, 0, 1 }});
        r.follow();
        r.engine.click.on.store(on, .release);
        r.engine.click.count.store(2, .release);
        r.engine.start.store(5000, .release);
        // Two bars, and what comes before the place in its bar.
        const wait = 2 * bar + 1160;
        try r.go(1000 * per, size);
        try expect(r.engine.click.left.load(.monotonic) <= wait - 1000 + 41 and r.engine.click.left.load(.monotonic) > wait - 1100);
        // The song has not begun, whatever the button shows.
        try expect(@as(f64, @bitCast(r.engine.clock.load(.monotonic))) < 0);
        try r.go((wait + 2000) * per - r.done, size);
        try equal(0, r.engine.click.left.load(.monotonic));
        const counted = [_]Knock{
            .{ 0, true },    .{ 960, false },  .{ 1920, false }, .{ 2880, false },
            .{ 3840, true }, .{ 4800, false }, .{ 5760, false }, .{ 6720, false },
            .{ 7680, true }, .{ 8640, false },
        };
        const more = [_]Knock{ .{ wait + 760, false }, .{ wait + 1720, false } };
        try knocks(&r, if (on) &(counted ++ more) else &counted);
        var out: [8]i64 = undefined;
        try std.testing.expectEqualSlices(i64, &.{ wait * per, (wait + 760) * per }, r.starts(null, &out));
        // That was for once.
        try r.stop();
        try r.go(1000 * per, size);
        try std.testing.expectEqualSlices(i64, &.{ 0, 760 * per }, r.starts(null, &out));
    };
}
test "whoever wants to begin elsewhere while bars are counted hears them anew, and STOP ends them" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    r.engine.click.count.store(1, .release);
    try r.go(1000 * per, 471);
    r.engine.start.store(2 * bar, .release);
    try r.go(1000 * per, 471);
    try equal(@as(f64, -1), @as(f64, @bitCast(r.engine.clock.load(.monotonic))));
    const done: i64 = @intCast(r.done);
    try r.go((bar - 500) * per, 471);
    // It has begun one bar after somebody went there, up to one buffer later.
    const position: f64 = @bitCast(r.engine.clock.load(.monotonic));
    try expect(position >= 2 * bar + 500 and position < 2 * bar + 500 + 20);
    try expect(done > 0);
    try r.stop();
    r.engine.click.count.store(1, .release);
    try r.go(1000 * per, 471);
    try r.stop();
    try equal(0, r.engine.click.left.load(.monotonic));
    try r.go(10 * per, 50);
    try equal(@as(f64, 2 * bar + 10), @as(f64, @bitCast(r.engine.clock.load(.monotonic))));
}
test "what somebody plays a little before the count is over belongs to the beginning" {
    for (sizes) |size| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        try r.line(Notes, &.{});
        r.follow();
        const t = r.track.state.track;
        t.recording.store(true, .release);
        r.engine.click.count.store(1, .release);
        const press = struct {
            fn press(x: *Rig, pitch: u7, on: bool) void {
                _ = x.engine.inbox.push(.{ .time = x.done, .port = 0, .on = on, .pitch = pitch, .velocity = 100 });
            }
        }.press;
        try r.go(2000 * per, size);
        press(&r, 60, true);
        try r.go(500 * per, size);
        press(&r, 60, false);
        try r.go((bar - 100) * per - r.done, size);
        press(&r, 62, true);
        try r.go((bar + 400) * per - r.done, size);
        press(&r, 62, false);
        try r.go(1000 * per, size);
        var n: usize = 0;
        while (t.takes.pop()) |x| switch (x) {
            .note => |k| {
                try equal(62, k.pitch);
                try equal(0, @as(f64, @floatFromInt(k.home.?)) + k.start);
                try std.testing.expectApproxEqAbs(400, k.end, 1);
                n += 1;
            },
            .press => |k| try equal(0, @as(f64, @floatFromInt(k.home)) + k.at),
            else => {},
        };
        try equal(1, n);
    }
}
