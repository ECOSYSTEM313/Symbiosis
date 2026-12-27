//! Clips that move the knobs of the rack.
const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Module = @import("module.zig");
const Track = @import("track.zig");
const Curves = Track.Curves;
const Pair = sig.Pair;
const full = Curves.full;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// Two tracks, one of each kind, and an output. There are 25 frames to a tick.
const Rig = struct {
    engine: Engine,
    patch: Patch,
    track: *Module = undefined,
    tape: *Module = undefined,
    out: *Module = undefined,
    /// Frames so far.
    done: usize = 0,
    clips: u32 = 0,
    fn init(r: *Rig) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        r.engine.tempo.store(120, .monotonic);
        r.track = try r.patch.add(.track);
        r.tape = try r.patch.add(.tape);
        r.out = try r.patch.add(.out);
        try r.patch.connect(r.tape, 0, r.out, 0);
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    fn publish(r: *Rig) !void {
        try r.engine.publish(&r.patch);
    }
    const Lane = struct { *const Module, u16, []const [2]i32 };
    fn lanes(r: *Rig, c: *Curves, list: []const Lane) !void {
        _ = r;
        for (list) |x| {
            const m, const index, const corners = x;
            const w = c.place(.{ .id = m.id, .index = index }, Module.describe(m.kind).params[index].labels != null).?;
            var points: [16]Curves.Point = undefined;
            for (points[0..corners.len], corners) |*p, at| p.* = .{ .at = @intCast(at[0]), .value = @intCast(at[1]), .wheel = w };
            try expect(c.put(w, points[0..corners.len]));
        }
    }
    /// Another clip for the MIDI track, a quarter bar for every step in `long`.
    fn play(r: *Rig, long: u16, list: []const Lane) !void {
        const c = try alloc.create(Track.Clip);
        defer alloc.destroy(c);
        r.clips += 1;
        c.* = .{ .id = r.clips, .sequencer = false, .steps = long * 4 };
        try r.lanes(&c.curves, list);
        r.give(c);
    }
    fn give(r: *Rig, c: *const Track.Clip) void {
        r.track.state.track.queued.store(c.id, .release);
        r.track.state.track.exchange.publish(c);
    }
    fn sound(r: *Rig, long: u16, loop: bool, list: []const Lane) !void {
        const c = try alloc.create(Module.Tape.Clip);
        defer alloc.destroy(c);
        r.clips += 1;
        c.* = .{ .id = r.clips, .steps = long * 4, .loop = loop };
        try r.lanes(&c.curves, list);
        r.tape.state.tape.give(c);
    }
    /// Plays on, in buffers of an odd size.
    fn go(r: *Rig, frames: usize, size: usize) void {
        r.engine.playing.store(true, .release);
        r.rest(frames, size);
    }
    fn rest(r: *Rig, frames: usize, size: usize) void {
        var buf: [512]Pair = undefined;
        var left = frames;
        while (left > 0) {
            const n = @min(left, size);
            r.engine.render(buf[0..n]);
            left -= n;
        }
        r.done += frames;
    }
};
const beat = 24000;
const bar = 4 * beat;

test "a clip moves a knob in time, and the knob itself stays where the hand has put it" {
    for ([_]usize{ 64, 17, 512 }) |size| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const amp = try r.patch.add(.amp);
        const filter = try r.patch.add(.filter);
        amp.set(0, 30);
        filter.set(0, 3);
        try r.publish();
        // Up over the whole bar, and another kind of filter with the second beat.
        try r.play(4, &.{ .{ amp, 0, &.{ .{ 0, 0 }, .{ 3839, full } } }, .{ filter, 0, &.{ .{ 0, 0 }, .{ 960, full } } }, .{ filter, 2, &.{.{ 0, full / 2 }} } });
        r.go(1, 1);
        try near(0, amp.heard(0), 0.001);
        try expect(filter.nearest(0) == 0 and amp.get(0) == 30 and filter.get(0) == 3);
        // Half of the way of a curved knob is the middle of its octaves.
        try near(@sqrt(20.0 * 20000), filter.heard(2), 0.1);
        r.go(beat - 2, size);
        // The last frame before the beat, and the beat.
        try equal(0, filter.nearest(0));
        try near(100.0 * 0.04 * @as(f32, @floatFromInt(r.done - 1)) / 3839, amp.heard(0), 0.002);
        r.go(2, 2);
        try equal(filter.about.params[0].max, filter.nearest(0));
        r.go(bar - beat - 1, size);
        try near(100, amp.heard(0), 0.1);
        // Around, and around once more.
        r.go(1, 1);
        try near(0, amp.heard(0), 0.05);
        r.go(bar + beat / 2, size);
        try near(12.5, amp.heard(0), 0.05);
        try expect(amp.get(0) == 30 and filter.get(0) == 3);
        // Where the song stands still, the knobs do too, and the hand has them again
        // once the clip is gone.
        r.engine.playing.store(false, .release);
        r.rest(3000, size);
        try near(12.5, amp.heard(0), 0.05);
        r.give(&Track.nothing);
        r.rest(1000, size);
        try expect(amp.heard(0) == 30 and amp.led(0) == null and filter.nearest(0) == 3 and !amp.ridden);
    }
}
test "within a block a knob is where it has to be for the notes that begin with it" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const filter = try r.patch.add(.filter);
    try r.publish();
    // Ten steps in a row, every one in the middle of a block.
    var steps: [10][2]i32 = undefined;
    for (&steps, 0..) |*s, i| s.* = .{ @intCast(i * 101), if (i % 2 == 0) 0 else full };
    try r.play(4, &.{.{ filter, 0, &steps }});
    r.engine.playing.store(true, .release);
    var buf: [64]Pair = undefined;
    for (0..380) |i| {
        r.engine.render(&buf);
        // The last step that begins with a frame of this block or before it.
        const tick = (i * 64 + 63) / 25;
        try equal(@as(i32, if (@min(9, tick / 101) % 2 == 0) 0 else filter.about.params[0].max), filter.nearest(0));
    }
}
test "a hand is stronger than the clip, until it lets go or the clip begins anew" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    try r.publish();
    amp.set(0, 77);
    amp.set(1, 66);
    try r.play(4, &.{ .{ amp, 0, &.{.{ 0, full / 2 }} }, .{ amp, 1, &.{.{ 0, full / 4 }} } });
    r.go(1000, 64);
    try expect(amp.heard(0) == 50 and amp.heard(1) == 25);
    amp.rides[0].hand.store(.holds, .monotonic);
    amp.rides[1].hand.store(.was, .monotonic);
    // At once, and also after the clip has gone round.
    try expect(amp.heard(0) == 77 and amp.led(1) == null and amp.heard(1) == 66);
    r.go(bar, 500);
    try expect(amp.heard(0) == 77 and amp.heard(1) == 66);
    amp.rides[0].hand.store(.away, .monotonic);
    try equal(50, amp.heard(0));
    amp.rides[0].hand.store(.holds, .monotonic);
    // The next clip begins. Only who still holds on is stronger.
    try r.play(4, &.{ .{ amp, 0, &.{.{ 0, full / 2 }} }, .{ amp, 1, &.{.{ 0, full / 4 }} } });
    r.go(bar, 500);
    try expect(amp.heard(0) == 77 and amp.heard(1) == 25);
    // The same if the song starts again.
    amp.rides[1].hand.store(.was, .monotonic);
    r.go(100, 100);
    try equal(66, amp.heard(1));
    r.engine.playing.store(false, .release);
    r.rest(100, 100);
    try equal(66, amp.heard(1));
    r.go(1, 1);
    try equal(25, amp.heard(1));
    // The track no longer moves any knobs.
    r.track.state.track.rides.store(false, .monotonic);
    amp.rides[0].hand.store(.away, .monotonic);
    r.go(64, 64);
    try expect(amp.heard(0) == 77 and amp.heard(1) == 66);
}
test "a clip takes the knobs over with its first bar, and gives back what it does not move" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    amp.set(1, 11);
    try r.publish();
    // Neither of them may show its other end where the bar begins.
    try r.play(4, &.{ .{ amp, 0, &.{ .{ 0, 0 }, .{ 3839, full } } }, .{ amp, 1, &.{.{ 0, full }} } });
    r.go(beat, 100);
    try r.play(4, &.{.{ amp, 0, &.{ .{ 0, full }, .{ 3839, 0 } } }});
    r.go(bar - beat - 20, 100);
    try expect(amp.heard(0) > 99.9 and amp.heard(1) == 100);
    for (0..40) |_| {
        r.go(1, 1);
        try expect(amp.heard(0) > 99.8);
    }
    try equal(11, amp.heard(1));
    r.go(beat, 100);
    try near(75, amp.heard(0), 0.1);
}
test "the clips of an audio track move knobs as well, whether they go round or not" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    amp.set(0, 5);
    try r.publish();
    try r.sound(4, true, &.{.{ amp, 0, &.{ .{ 0, 0 }, .{ 3839, full } } }});
    r.go(bar + beat, 100);
    try near(25, amp.heard(0), 0.05);
    // Plays once, and leaves the knob where it ends.
    try r.sound(1, false, &.{ .{ amp, 0, &.{ .{ 0, full }, .{ 959, full / 2 } } }, .{ r.out, 0, &.{.{ 0, full / 2 }} } });
    r.go(bar - beat - 20, 77);
    try near(100, amp.heard(0), 0.1);
    try equal(80, r.out.nearest(0));
    // In the middle of this block the other clip begins, and the output hears it.
    r.go(40, 40);
    try near(100, amp.heard(0), 0.1);
    try equal(25, r.out.nearest(0));
    r.go(2 * bar + beat / 2, 100);
    try near(50, amp.heard(0), 0.01);
    try r.sound(4, true, &.{});
    r.go(bar, 100);
    try expect(amp.heard(0) == 5 and r.out.heard(0) == 80);
}
test "what hears the song late gets its knobs as late" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const limiter = try r.patch.add(.limiter);
    const after = try r.patch.add(.mix);
    const beside = try r.patch.add(.amp);
    try r.patch.connect(r.tape, 0, limiter, 0);
    try r.patch.connect(limiter, 0, after, 0);
    try r.patch.connect(after, 0, r.out, 0);
    after.set(0, 3);
    beside.set(0, 3);
    limiter.set(3, 2);
    try r.publish();
    const late = limiter.late();
    try equal(287, late);
    const ramp: []const [2]i32 = &.{ .{ 0, 0 }, .{ 3839, full } };
    try r.play(4, &.{ .{ after, 0, ramp }, .{ beside, 0, ramp } });
    // Before the song has come so far, it is where the clip begins.
    r.go(200, 50);
    try near(0, after.heard(0), 0.001);
    r.go(beat - 200, 50);
    try near(25 - 100.0 * 0.04 * 287 / 3839.0, after.heard(0), 0.01);
    try near(25, beside.heard(0), 0.01);
    // The end of a clip is late, too.
    try r.play(4, &.{.{ beside, 0, &.{.{ 0, full }} }});
    r.go(bar - beat + 280, 10);
    try expect(after.heard(0) > 99.5 and beside.heard(0) == 100);
    r.go(20, 10);
    try expect(after.heard(0) == 3 and after.led(0) == null);
}
test "knobs that nobody may move stay, and lanes of modules that are gone do no harm" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const limiter = try r.patch.add(.limiter);
    const channel = try r.patch.add(.channel);
    const gone = try r.patch.add(.amp);
    const rack = try r.patch.add(.drums);
    const pad = (try r.patch.setPad(rack, 3, .vampyre)).?;
    try r.publish();
    const all: []const [2]i32 = &.{.{ 0, full }};
    try expect(!limiter.moves(3) and limiter.moves(0) and !limiter.moves(4) and !channel.moves(3) and !channel.moves(4) and channel.moves(2) and channel.moves(5));
    try r.play(4, &.{ .{ limiter, 3, all }, .{ channel, 3, all }, .{ channel, 4, all }, .{ channel, 2, all }, .{ gone, 0, all }, .{ pad, 0, all }, .{ rack, 2, all } });
    r.patch.remove(gone.id);
    try r.publish();
    r.go(100, 100);
    try expect(limiter.nearest(3) == 0 and channel.nearest(3) == 0 and channel.nearest(4) == 0 and channel.nearest(2) == 1);
    // On a pad as well, and on the rack that it stands in.
    try expect(pad.nearest(0) == pad.about.params[0].max and rack.nearest(2) == 125);
    // Out of the rack and back again, it comes as the hand has left it.
    pad.refs += 1;
    try expect(pad.led(0) != null);
    r.patch.remove(pad.id);
    try r.publish();
    r.go(100, 100);
    r.give(&Track.nothing);
    r.go(bar, 100);
    try r.patch.modules.append(alloc, pad);
    try r.publish();
    r.go(100, 100);
    try expect(pad.led(0) == null and pad.heard(0) == @as(f32, @floatFromInt(pad.get(0))));
}
test "while the whole rack rests, a knob whose lane is gone goes back" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    try r.publish();
    try r.play(4, &.{.{ amp, 0, &.{.{ 0, full / 2 }} }});
    r.go(100, 100);
    r.engine.playing.store(false, .release);
    r.rest(100, 100);
    r.engine.quiet = 100;
    r.rest(100, 100);
    try equal(50, amp.heard(0));
    r.give(&Track.nothing);
    r.rest(100, 100);
    try expect(amp.led(0) == null and r.engine.quiet >= 100);
}
test "faders and knobs find every value again on their way" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const channel = try r.patch.add(.channel);
    const filter = try r.patch.add(.filter);
    for ([_]*Module{ channel, r.out, filter }) |m| for (m.about.params, 0..) |*p, i| {
        var v = p.min;
        while (v <= p.max) : (v += 1 + @divTrunc(p.max - p.min, 50)) try near(@as(f32, @floatFromInt(v)), m.valueAt(i, m.shareAt(i, @floatFromInt(v))), 0.02 + 0.0001 * @as(f32, @floatFromInt(@abs(v))));
    };
    // Zero decibels are near the top of a fader.
    try expect(channel.shareAt(0, 100) > 0.85 and channel.shareAt(1, 0) == 0.5 and channel.fades(0) and !channel.fades(5));
}
