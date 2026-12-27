//! A song whose tempo changes on the way: what is due comes with its frame, and
//! sounds that go at their own speed stay where they belong.
const std = @import("std");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Tape = @import("tape.zig");
const Tempo = @import("tempo.zig");
const parts = @import("timeline_tests.zig");
const Rig = parts.Rig;
const Notes = parts.Notes;
const Audio = parts.Audio;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const bar = Track.bar;

const steps = [_]Tempo.Step{ .{ .at = 960, .bpm = 61.5 }, .{ .at = 2000, .bpm = 187.25 }, .{ .at = bar, .bpm = 97 }, .{ .at = bar + 7, .bpm = 240 }, .{ .at = 2 * bar, .bpm = 40 } };
const course = Tempo.Course{ .base = 120, .steps = &steps };
/// The first frame that is not before a place, if the song has begun with another.
fn frameOf(from: f64, tick: f64) i64 {
    return @intFromFloat(@ceil(course.seconds(from, tick) * 48000 - 0.0001));
}
/// A note on every 32nd.
fn ladder() !*Notes {
    const x = try Notes.make(.{ .sequencer = false, .steps = 48 });
    for (0..96) |i| try expect(x.clip.add(.{ .start = @intCast(i * 120), .length = 50, .lane = 0, .pitch = @intCast(20 + i), .velocity = 100 }));
    return x;
}

test "notes come with their frame wherever the tempo changes, for any size of buffer" {
    const notes = try ladder();
    defer Notes.drop(notes);
    for ([_]usize{ 512, 64, 17, 1 }) |size| for ([_]i64{ 0, 1500, bar + 3 }) |from| {
        if (size == 1 and from > 0) continue;
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        try r.engine.chart(&steps);
        try r.line(Notes, &.{.{ notes, 0, 3 * bar, 0, 1 }});
        r.follow();
        r.engine.start.store(from, .release);
        const far = frameOf(@floatFromInt(from), 2 * bar + 900);
        try r.go(@intCast(far), size);
        var n: usize = 0;
        for (r.heard.items) |x| if (x.on) {
            const tick = (@as(i64, x.pitch) - 20) * 120;
            try equal(frameOf(@floatFromInt(from), @floatFromInt(tick)), x.frame);
            n += 1;
        };
        try equal(@as(usize, @intCast(@divFloor(2 * bar + 899, 120) - @divFloor(from + 119, 120) + 1)), n);
        try near(2 * bar + 900, r.engine.place().?, 0.02);
        try equal(40, r.engine.speed());
    };
}
test "the loop of the timeline brings back the tempo from where it begins" {
    const notes = try ladder();
    defer Notes.drop(notes);
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    try r.engine.chart(&steps);
    try r.line(Notes, &.{.{ notes, 0, 3 * bar, 0, 1 }});
    r.follow();
    r.loop(480, bar + 240);
    const round = course.seconds(480, bar + 240) * 48000;
    try r.go(@intFromFloat(4.5 * round), 300);
    // Each time around takes as long as that, down to the frame.
    var room: [64]i64 = undefined;
    const first = r.starts(20 + 16, &room);
    try equal(4, first.len);
    for (first, 0..) |at, i| try equal(@as(i64, @intFromFloat(@ceil(course.seconds(0, 1920) * 48000 + @as(f64, @floatFromInt(i)) * round - 0.001))), at);
}
/// Each frame of it says which one it is.
fn ruler(frames: usize) !*Tape.Sound {
    const x = try alloc.alloc(sig.Pair, frames);
    for (x, 0..) |*y, i| y.* = sig.both(@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(frames)));
    return .init(alloc, "ruler", 48000, x);
}
test "a sound that does not follow the tempo is where it would be if the song had played since it began" {
    const long = 400_000;
    const s = try ruler(long);
    defer s.release();
    for ([_]bool{ false, true }) |back| {
        const audio = try Audio.make(.{ .comp = .one(.{ .sound = s, .from = 1000 }), .steps = 40, .warp = .off, .reverse = back });
        audio.clip.comp.hold();
        defer Audio.drop(audio);
        for ([_]i64{ 480, 1700, 2300, bar + 5, 2 * bar + 100 }) |from| {
            var r: Rig = undefined;
            try r.init(120);
            defer r.deinit();
            try r.engine.chart(&steps);
            try r.line(Audio, &.{.{ audio, 480, 3 * bar, 0, 1 }});
            r.follow();
            r.engine.start.store(from, .release);
            // Past what fades in.
            try r.go(400, 64);
            const t = &r.tape.state.tape.head;
            const gone = course.seconds(480, @floatFromInt(from)) * 48000 + 400;
            const at = @as(f64, @floatFromInt(t.base)) + @as(f64, @floatFromInt(t.way)) * t.where;
            const end = @min(long, 1000 + @round(course.seconds(480, 480 + 40 * 240) * 48000)) - 1;
            try near(if (back) end - gone else 1000 + gone, at, 1);
        }
    }
}
test "a sound that follows the tempo is with every beat where that beat is in it" {
    const s = try ruler(400_000);
    defer s.release();
    for ([_]Tape.Warp{ .repitch, .beats, .tones, .texture }) |warp| {
        const audio = try Audio.make(.{ .comp = .one(.{ .sound = s, .tempo = 12000 }), .steps = 40, .warp = warp });
        audio.clip.comp.hold();
        defer Audio.drop(audio);
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        try r.engine.chart(&steps);
        try r.line(Audio, &.{.{ audio, 0, 40 * 240, 0, 1 }});
        r.follow();
        for ([_]f64{ 480, 960, 1500, 2100, bar + 100, 2 * bar + 50 }) |place| {
            try r.go(@intCast(frameOf(0, place) - @as(i64, @intCast(r.done))), 333);
            try near(place * 25, r.tape.state.tape.head.nominal, 3);
        }
    }
}
test "what is heard late follows a tempo that changes just as late" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    try r.engine.chart(&steps);
    var random = std.Random.DefaultPrng.init(2);
    const p = &r.engine.past;
    r.engine.playing.store(true, .release);
    var done: f64 = 0;
    while (done < 100_000) {
        const n = 1 + random.random().uintLessThan(usize, 700);
        try r.go(n, 700);
        done += @floatFromInt(n);
        for ([_]f64{ 100, 5000, 30_000 }) |late| {
            if (late > done) continue;
            // By then the block is over.
            const spot = p.ago(late);
            try near(course.later(0, (done - late) / 48000), spot.position, 0.0001);
        }
    }
}

const bends = [_]Tempo.Step{
    .{ .at = 2400, .bpm = 220, .ramp = true },
    .{ .at = 3840, .bpm = 79.35, .ramp = true },
    .{ .at = 4409, .bpm = 170 },
    .{ .at = 4410, .bpm = 45, .ramp = true },
    .{ .at = 5120, .bpm = 210, .ramp = true },
    .{ .at = 7300, .bpm = 105.7, .ramp = true },
};
const ramped = Tempo.Course{ .base = 120, .steps = &bends };

test "tempo ramps schedule every MIDI note on the correct frame through seeks and buffer changes" {
    const notes = try ladder();
    defer Notes.drop(notes);
    for ([_]usize{ 512, 17, 1 }) |size| for ([_]i64{ 0, 1423, 3869 }) |from| {
        if (size == 1 and from > 0) continue;
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        try r.engine.chart(&bends);
        try r.line(Notes, &.{.{ notes, 0, 3 * bar, 0, 1 }});
        r.follow();
        r.engine.start.store(from, .release);
        const start: f64 = @floatFromInt(from);
        const duration = ramped.seconds(start, 8000);
        const frames: usize = @intFromFloat(@ceil(48000 * duration));
        try r.go(frames, size);
        var n = @divFloor(from + 119, 120);
        for (r.heard.items) |x| if (x.on) {
            const tick: f64 = @floatFromInt(n * 120);
            try equal(n + 20, @as(i64, x.pitch));
            try equal(@as(i64, @intFromFloat(@ceil(48000 * ramped.seconds(start, tick) - 1e-6))), x.frame);
            n += 1;
        };
        try equal(67, n);
        try near(ramped.later(start, @as(f64, @floatFromInt(frames)) / 48000), r.engine.place().?, 0.00001);
        const past = &r.engine.past;
        try expect(past.count < 20);
        for ([_]f64{ 1, 29999, 56000 }) |late| {
            if (late >= @as(f64, @floatFromInt(frames))) continue;
            const spot = past.ago(late);
            const tick = ramped.later(start, (@as(f64, @floatFromInt(frames)) - late) / 48000);
            try near(tick, spot.position, 0.00001);
            try near(ramped.at(tick), spot.tempo, 0.00001);
        }
    };
}
test "a loop between two points of a tempo ramp retains fractional frames on every wrap" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    try r.engine.chart(&bends);
    r.engine.start.store(800, .release);
    r.loop(800, 1417);
    const seconds = ramped.seconds(800, 1417);
    const total: usize = @intFromFloat(@ceil((27 * seconds + ramped.seconds(800, 1017)) * 48000));
    try r.go(total, 307);
    const target = ramped.later(800, @as(f64, @floatFromInt(total)) / 48000 - 27 * seconds);
    try near(target, r.engine.place().?, 1e-5);
    try near(target + 27 * 617, r.engine.where().?, 1e-5);
}
