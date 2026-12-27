//! Several devices, their channels and their wheels, from the queue of the
//! engine to the instruments and out again.
const std = @import("std");
const midi = @import("midi");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Engine = @import("engine.zig");
const Voices = @import("voices.zig");
const Session = @import("../app/session.zig");
const Hand = @import("tests.zig").Hand;
const Pair = sig.Pair;
const Wheel = Track.Curves.Wheel;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// A track by itself, while the song stands still.
const Solo = struct {
    m: *Module,
    fn init() !Solo {
        const m = try Module.create(alloc, .track, 1, 48000);
        for (&m.state.track.hears) |*h| h.store(0, .monotonic);
        return .{ .m = m };
    }
    fn play(x: Solo, live: []const sig.Live) *const sig.Notes {
        x.m.state.track.process(x.m.out, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64, .live = live });
        return &x.m.out[Track.all].notes;
    }
    fn key(x: Solo, port: u8, channel: u4, on: bool, pitch: u7) []const sig.Note {
        return x.play(&.{.{ .frame = 5, .on = on, .pitch = pitch, .velocity = 90, .port = port, .channel = channel }}).slice();
    }
    fn turn(x: Solo, port: u8, channel: u4, number: u8, value: f32) []const sig.Turn {
        return x.play(&.{.{ .frame = 7, .port = port, .channel = channel, .move = .{ .number = number, .value = value } }}).moves();
    }
};
test "a track hears the devices and channels it was given, and ends what it began" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    t.hears[2].store(1 << 0 | 1 << 4 | 1 << 9, .monotonic);
    t.hears[7].store(0xffff, .monotonic);
    t.lane.store(1, .monotonic);
    t.tenth.store(Track.drum_lane, .monotonic);
    try equal(0, x.key(2, 1, true, 60).len);
    try equal(0, x.key(3, 0, true, 60).len);
    try equal(0, x.key(sig.computer, 0, true, 60).len);
    const first = x.key(2, 4, true, 60);
    try expect(first.len == 1 and first[0].on and first[0].lane == 1 and first[0].frame == 5 and !first[0].drum);
    try equal(1, x.m.out[Track.first_lane + 1].notes.count);
    // Somebody else has the same key. It neither starts nor ends it.
    try equal(0, x.key(7, 4, true, 60).len);
    try equal(0, x.key(2, 0, true, 60).len);
    try equal(0, x.key(7, 4, false, 60).len);
    // On channel 10 it is a drum, and plays at the same time.
    const drum = x.key(2, 9, true, 60);
    try expect(drum.len == 1 and drum[0].drum and drum[0].lane == Track.drum_lane);
    // The keys now play another lane, and this device another track.
    t.lane.store(0, .monotonic);
    t.hears[2].store(0, .monotonic);
    const last = x.key(2, 4, false, 60);
    try expect(last.len == 1 and !last[0].on and last[0].lane == 1);
    const quiet = x.key(2, 9, false, 60);
    try expect(quiet.len == 1 and !quiet[0].on and quiet[0].drum);
    try equal(0, x.key(2, 4, true, 60).len);
    try expect(t.down == 0 and t.total == 0);
    // The computer has no drums of its own.
    t.hears[sig.computer].store(0xffff, .monotonic);
    try equal(0, x.key(sig.computer, 9, true, 50)[0].lane);
}
test "whoever lets go of a wheel is heard by the track that heard it move" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    t.hears[0].store(1, .monotonic);
    t.lane.store(2, .monotonic);
    try equal(0, x.turn(1, 0, midi.bend, 0.5).len);
    for ([_]u8{ midi.bend, midi.modulation, midi.pedal, midi.pressure, 74 }) |number| {
        const got = x.turn(0, 0, number, 0.5);
        try expect(got.len == 1 and got[0].number == number and got[0].value == 0.5 and got[0].lane == 2 and got[0].frame == 7);
        try equal(1, x.m.out[Track.first_lane + 2].notes.turns);
        try equal(0, x.m.out[Track.first_lane + 1].notes.turns);
    }
    // The device plays another track by now, and this one another lane.
    t.hears[0].store(0, .monotonic);
    t.lane.store(0, .monotonic);
    for ([_]u8{ midi.bend, midi.modulation, midi.pedal, midi.pressure, 74 }) |number| {
        try equal(0, x.turn(0, 0, number, 0.25).len);
        const rest = x.turn(0, 0, number, 0);
        // The others stay where they were left.
        try equal(@as(usize, if (Track.Curves.springs(number)) 1 else 0), rest.len);
        if (rest.len > 0) try expect(rest[0].lane == 2 and rest[0].value == 0);
        try equal(0, x.turn(0, 0, number, 0).len);
    }
}
test "a full list of wheels still learns where they come to rest" {
    var n = sig.Notes{};
    for (0..200) |i| try expect(n.turn(.{ .frame = 0, .lane = @intCast(i % 2), .number = 129, .value = @as(f32, @floatFromInt(i % 100)) / 100 }));
    try expect(n.turn(.{ .frame = 0, .lane = 0, .number = 129, .value = 0 }));
    try expect(n.turn(.{ .frame = 0, .lane = 1, .number = 129, .value = 0.5 }));
    try expect(!n.turn(.{ .frame = 0, .lane = 2, .number = 129, .value = 0.5 }));
    try equal(64, n.moves().len);
    var last: [2]f32 = undefined;
    for (n.moves()) |t| last[t.lane] = t.value;
    try expect(last[0] == 0 and last[1] == 0.5);
    n.clear();
    try expect(n.moves().len == 0 and n.slice().len == 0);
}

/// A track while the song plays, with 25 frames to a tick. Everything that its
/// wheels do is written down.
const Reel = struct {
    m: *Module,
    clip: *Track.Clip,
    frame: usize = 0,
    seen: std.ArrayList(Seen) = .empty,
    /// The same for its notes.
    heard: std.ArrayList(Heard) = .empty,
    const Seen = struct { frame: usize, wheel: Wheel, value: f32 };
    const Heard = struct { usize, bool, u7 };
    fn init() !Reel {
        const m = try Module.create(alloc, .track, 1, 48000);
        errdefer m.release();
        const clip = try alloc.create(Track.Clip);
        clip.* = .{ .sequencer = false, .steps = 4 };
        return .{ .m = m, .clip = clip };
    }
    fn deinit(x: *Reel) void {
        x.seen.deinit(alloc);
        x.heard.deinit(alloc);
        alloc.destroy(x.clip);
        x.m.release();
    }
    fn curve(x: *Reel, w: Wheel, corners: []const [2]i32) !void {
        var list: [16]Track.Curves.Point = undefined;
        for (list[0..corners.len], corners) |*p, c| p.* = .{ .at = @intCast(c[0]), .value = @intCast(c[1]), .wheel = w };
        try expect(x.clip.curves.put(w, list[0..corners.len]));
    }
    fn launch(x: *Reel) void {
        x.m.state.track.queued.store(x.clip.id, .monotonic);
        x.m.state.track.exchange.publish(x.clip);
    }
    /// Until a tick of the song, with moves of a hand at other ticks.
    fn play(x: *Reel, playing: bool, tick: usize, live: []const struct { usize, u8, f32 }) !void {
        x.seen.clearRetainingCapacity();
        x.heard.clearRetainingCapacity();
        while (x.frame < tick * 25) {
            const frames = @min(64, tick * 25 - x.frame);
            var moves: [8]sig.Live = undefined;
            var n: usize = 0;
            for (live) |l| if (l[0] * 25 >= x.frame and l[0] * 25 < x.frame + frames) {
                moves[n] = .{ .frame = @intCast(l[0] * 25 - x.frame), .move = .{ .number = l[1], .value = l[2] } };
                n += 1;
            };
            x.m.state.track.process(x.m.out, &.{ .rate = 48000, .tempo = 120, .playing = playing, .jump = x.frame == 0, .position = @as(f64, @floatFromInt(x.frame)) * 0.04, .increment = 0.04, .frames = frames, .live = moves[0..n] });
            const list = x.m.out[Track.all].notes.moves();
            for (list, 0..) |*y, i| {
                try expect(y.frame < frames and (i == 0 or list[i - 1].frame <= y.frame));
                try x.seen.append(alloc, .{ .frame = x.frame + y.frame, .wheel = .of(@intCast(y.lane), y.number, y.pitch), .value = y.value });
            }
            for (x.m.out[Track.all].notes.slice()) |*y| try x.heard.append(alloc, .{ x.frame + y.frame, y.on, y.pitch });
            x.frame += frames;
        }
    }
    /// The value that a wheel took last.
    fn last(x: *const Reel, w: Wheel) ?f32 {
        var value: ?f32 = null;
        for (x.seen.items) |y| if (y.wheel == w) {
            value = y.value;
        };
        return value;
    }
};
const bent = Wheel.of(0, midi.bend, null);
const lever = Wheel.of(0, midi.modulation, null);
const foot = Wheel.of(0, midi.pedal, null);
test "the wheels of a clip move with it, on time and no more often than those of a device" {
    var x = try Reel.init();
    defer x.deinit();
    const other = Wheel.of(2, midi.pressure, 60);
    try x.curve(bent, &.{ .{ 0, -8192 }, .{ 500, 8192 }, .{ 501, 0 } });
    try x.curve(foot, &.{ .{ 0, 0 }, .{ 100, 8192 }, .{ 101, 0 }, .{ 3000, 8192 } });
    try x.curve(other, &.{.{ 7, 4096 }});
    x.launch();
    try x.play(true, 1920, &.{});
    var feet: [6]usize = undefined;
    var n: usize = 0;
    var bends: usize = 0;
    for (x.seen.items) |y| {
        const tick = @as(f64, @floatFromInt(y.frame % 24000)) / 25;
        if (y.wheel == foot) {
            feet[n] = y.frame;
            try equal(@as(f32, if (tick == 100) 1 else 0), y.value);
            n += 1;
        } else if (y.wheel == bent) {
            bends += 1;
            try near(@as(f32, @floatCast(Track.Curves.at(x.clip.curves.of(bent), tick) / 8192)), y.value, 0.001);
        } else {
            // It stands still, and is only said again as the clip starts over.
            try expect(y.wheel == other and y.value == 0.5 and y.frame % 24000 == 0);
        }
    }
    // The pedal goes down and up again on the very frame, also between two blocks.
    try std.testing.expectEqualSlices(usize, &.{ 0, 2500, 2525, 24000, 26500, 26525 }, feet[0..n]);
    // Half a second of slopes, and a device sends two hundred in a second.
    try expect(bends > 90 and bends < 110);
    // Somebody takes the bend away while it is bent, and changes another.
    try x.play(true, 2020, &.{});
    try expect(x.last(bent).? < -0.5);
    try x.curve(bent, &.{});
    try x.curve(other, &.{.{ 0, 8192 }});
    x.launch();
    try x.play(true, 2050, &.{});
    try expect(x.last(bent).? == 0 and x.last(other).? == 1);
}
test "a hand is stronger than the clip, until it lets go or the clip starts over" {
    var x = try Reel.init();
    defer x.deinit();
    try x.curve(bent, &.{ .{ 0, 4096 }, .{ 900, 0 } });
    try x.curve(lever, &.{ .{ 0, 0 }, .{ 900, 8192 } });
    x.launch();
    // The clip is at a third when the hand comes, and goes on behind it.
    try x.play(true, 1000, &.{ .{ 300, midi.bend, -0.25 }, .{ 320, midi.bend, -1 }, .{ 600, midi.bend, 0 }, .{ 400, midi.modulation, 0.125 } });
    var alone: usize = 0;
    for (x.seen.items) |y| {
        const tick = @as(f32, @floatFromInt(y.frame)) / 25;
        const clip = if (y.wheel == bent) 0.5 - tick / 1800 else tick / 900;
        if (y.wheel == bent and tick >= 300 and tick <= 600) {
            try expect(y.value == -0.25 or y.value == -1 or y.value == 0);
            alone += 1;
        } else if (y.wheel == lever and tick >= 400 and tick < 960) {
            try equal(0.125, y.value);
            alone += 1;
        } else if (tick < 960) {
            try near(clip, y.value, 0.01);
            // It is back within a few milliseconds.
            if (y.wheel == bent and tick > 600) try expect(tick < 610 or y.value < 0.17);
        } else if (y.wheel == lever) try expect(y.value < 0.05);
    }
    try equal(4, alone);
    // Whoever still turns it as the clip starts over holds it for a moment longer.
    try x.play(true, 2880, &.{ .{ 1900, midi.modulation, 0.5 }, .{ 1930, midi.modulation, 0.625 }, .{ 2000, midi.modulation, 0.75 } });
    alone = 0;
    var behind: usize = 0;
    for (x.seen.items) |y| if (y.wheel == lever) {
        const tick = @as(f32, @floatFromInt(y.frame)) / 25;
        if (tick >= 1900 and tick < 2000 + 96) {
            try equal(@as(f32, if (tick < 1930) 0.5 else if (tick < 2000) 0.625 else 0.75), y.value);
            alone += 1;
        } else if (tick > 1920) {
            try near((tick - 1920) / 900, y.value, 0.02);
            behind += 1;
        }
    };
    try expect(alone == 3 and behind > 50);
}
test "wheels go back to where they belong when their clip ends" {
    const knob = Wheel.of(0, 74, null);
    const known = Wheel.of(0, 71, null);
    for ([_]bool{ false, true }) |stops| {
        var x = try Reel.init();
        defer x.deinit();
        for ([_]Wheel{ bent, lever, foot, knob, known }) |w| try x.curve(w, &.{.{ 0, 8192 }});
        // The hand has moved two of them before.
        try x.play(false, 0, &.{});
        x.frame = 0;
        const t = x.m.state.track;
        const before = [_]sig.Live{ .{ .frame = 0, .move = .{ .number = midi.modulation, .value = 0.25 } }, .{ .frame = 0, .move = .{ .number = 71, .value = 0.75 } } };
        t.process(x.m.out, &.{ .rate = 48000, .tempo = 150, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64, .live = &before });
        x.launch();
        try x.play(true, 3000, &.{});
        for ([_]Wheel{ bent, lever, foot, knob, known }) |w| try equal(1, x.last(w).?);
        if (stops) {
            try x.play(false, 3010, &.{});
        } else {
            // The next clip begins with the next bar and does not use them.
            x.clip.curves = .{};
            x.clip.id = 2;
            x.launch();
            try x.play(true, 3839, &.{});
            try expect(x.last(bent) == null);
            try x.play(true, 3850, &.{});
            for (x.seen.items) |y| try equal(96000, y.frame);
        }
        try expect(x.last(bent).? == 0 and x.last(lever).? == 0.25 and x.last(foot).? == 0 and x.last(known).? == 0.75);
        // Where this one was before nobody can say, so it stays.
        try expect(x.last(knob) == null);
        try equal(4, x.seen.items.len);
    }
}

test "the pedal of a clip holds its notes, until it comes up or the clip is over" {
    for (0..3) |how| {
        var x = try Reel.init();
        defer x.deinit();
        try x.curve(foot, &.{ .{ 0, 0 }, .{ 80, 8192 }, .{ 400, 0 }, .{ 890, 8192 } });
        for ([_][2]u32{ .{ 100, 60 }, .{ 300, 61 }, .{ 500, 62 }, .{ 900, 63 } }) |n| {
            try expect(x.clip.add(.{ .start = n[0], .length = 50, .lane = 0, .pitch = @intCast(n[1]), .velocity = 100 }));
        }
        x.launch();
        // The last one is let go of as the clip starts over with the pedal up.
        try x.play(true, 1000, &.{});
        const want = [_]Reel.Heard{ .{ 2500, true, 60 }, .{ 7500, true, 61 }, .{ 10000, false, 60 }, .{ 10000, false, 61 }, .{ 12500, true, 62 }, .{ 13750, false, 62 }, .{ 22500, true, 63 }, .{ 24000, false, 63 } };
        for (want, x.heard.items) |a, b| try equal(a, b);
        try equal(want.len, x.heard.items.len);
        // Here its key is up, but not the pedal.
        try x.play(true, 960 + 200, &.{});
        try expect(x.heard.items.len == 1 and x.heard.items[0][1]);
        const at = x.frame;
        switch (how) {
            // The song stops, the pedal is taken out of the clip, or a foot
            // takes it over.
            0 => try x.play(false, 1170, &.{}),
            1 => {
                x.clip.curves = .{};
                x.launch();
                try x.play(true, 1170, &.{});
            },
            else => {
                try x.play(true, 1170, &.{ .{ 1161, midi.pedal, 1 }, .{ 1165, midi.pedal, 0 } });
                try expect(x.heard.items.len == 1 and x.heard.items[0][0] == 1165 * 25);
                continue;
            },
        }
        try expect(x.heard.items.len == 1 and x.heard.items[0][0] == at and !x.heard.items[0][1] and x.heard.items[0][2] == 60);
    }
}
test "wheels leave on the channel of their lane, in the order of time" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.addStrip(.synth);
    const e = &s.engine;
    e.sending.store(true, .release);
    // A tick of this clock is half a frame. The last buffer began at 512.
    e.time = .{ .now = 1536, .heard = 5000, .frame = 2 };
    const frame = struct {
        fn f(i: u64) u64 {
            return 512 + 2 * i;
        }
    }.f;
    s.pickLane(1);
    const wheel = struct {
        fn f(x: *Engine, i: u64, m: sig.Move) void {
            _ = x.inbox.push(.{ .time = 512 + 2 * i, .port = 3, .move = m });
        }
    }.f;
    s.ports[3] = .from("Keys");
    s.arm();
    wheel(e, 10, .{ .number = midi.bend, .value = -1 });
    wheel(e, 100, .{ .number = midi.modulation, .value = 1 });
    _ = e.inbox.push(.{ .time = frame(100), .port = 3, .on = true, .pitch = 60, .velocity = 70 });
    wheel(e, 101, .{ .number = midi.pressure, .value = 0.5 });
    wheel(e, 102, .{ .number = midi.pressure, .value = 0.5, .pitch = 60 });
    wheel(e, 200, .{ .number = midi.bend, .value = 1 });
    wheel(e, 300, .{ .number = midi.bend, .value = 0 });
    wheel(e, 400, .{ .number = midi.bend, .value = 0.5 });
    var buf: [512]Pair = undefined;
    e.render(&buf);
    // The second track has channels 4 to 6, and this is its second lane.
    const want = [_]struct { u64, [3]u8 }{
        .{ 10, .{ 0xe4, 0, 0 } },    .{ 100, .{ 0xb4, 1, 127 } },
        .{ 100, .{ 0x94, 60, 70 } }, .{ 101, .{ 0xd4, 64, 0 } },
        .{ 102, .{ 0xa4, 60, 64 } }, .{ 200, .{ 0xe4, 127, 127 } },
        .{ 300, .{ 0xe4, 0, 64 } },  .{ 400, .{ 0xe4, 0, 96 } },
    };
    for (want) |w| {
        const got = e.outbox.pop().?;
        try equal(w[1], got.message);
        try equal(5000 + 2 * w[0], got.time);
    }
    try equal(null, e.outbox.pop());
    // The track goes, and nothing outside stays bent or held.
    try s.removeStrip(1);
    e.render(&buf);
    var ends: usize = 0;
    while (e.outbox.pop()) |m| {
        const found = for ([_][3]u8{ .{ 0x84, 60, 64 }, .{ 0xe4, 0, 64 }, .{ 0xb4, 1, 0 }, .{ 0xd4, 0, 0 }, .{ 0xa4, 60, 0 } }) |want_end| {
            if (std.mem.eql(u8, &m.message, &want_end)) break true;
        } else false;
        try expect(found);
        ends += 1;
    }
    try equal(5, ends);
}
test "voices bend with their own lane, and show its wheels at their jacks" {
    var v = Voices{};
    var out: [6]sig.Signal = @splat(.silent(.cv));
    var notes = sig.Notes{};
    const how = Voices.Manner{ .used = 4, .glide = 1, .legato = false, .bend = 0.5, .reach = 1 };
    for ([_]struct { u4, u7 }{ .{ 0, 60 }, .{ 1, 72 }, .{ 1, 84 } }) |k| _ = notes.push(.{ .frame = 0, .on = true, .lane = k[0], .pitch = k[1], .velocity = 127, .drum = false });
    _ = notes.turn(.{ .frame = 3, .lane = 1, .number = midi.bend, .value = 1 });
    _ = notes.turn(.{ .frame = 4, .lane = 0, .number = midi.modulation, .value = 0.25 });
    _ = notes.turn(.{ .frame = 5, .lane = 1, .number = midi.pressure, .value = 0.5 });
    _ = notes.turn(.{ .frame = 6, .lane = 1, .number = midi.pressure, .value = 0.75, .pitch = 84 });
    v.process(&how, &.{&notes}, &out, 16);
    const at = struct {
        fn f(o: *const [6]sig.Signal, jack: usize, voice: usize, i: usize) f32 {
            return o[jack].cv.data[voice][i];
        }
    }.f;
    // Which voice has which key.
    var of: [3]usize = undefined;
    for (0..4) |k| for ([_]f32{ 0, 1, 2 }, &of) |pitch, *to| if (at(&out, 1, k, 1) == 1 and at(&out, 0, k, 1) == pitch) {
        to.* = k;
    };
    for ([_]f32{ 0, 1, 2 }, of, 0..) |pitch, k, i| {
        try equal(pitch, at(&out, 0, k, 2));
        try equal(pitch + @as(f32, if (i > 0) 0.5 else 0), at(&out, 0, k, 3));
        try equal(@as(f32, if (i == 0) 0.25 else 0), at(&out, 3, k, 4));
        try equal(@as(f32, if (i > 0) 0.5 else 0), at(&out, 4, k, 5));
        try equal(([_]f32{ 0, 0.5, 0.75 })[i], at(&out, 4, k, 6));
    }
    // It also bends what is only fading away, and a new key starts without pressure.
    notes.clear();
    _ = notes.push(.{ .frame = 0, .on = false, .lane = 1, .pitch = 84, .velocity = 0, .drum = false });
    _ = notes.turn(.{ .frame = 2, .lane = 1, .number = midi.bend, .value = -1 });
    _ = notes.turn(.{ .frame = 2, .lane = 1, .number = midi.pressure, .value = 0 });
    v.process(&how, &.{&notes}, &out, 16);
    try equal(1.5, at(&out, 0, of[2], 2));
    notes.clear();
    _ = notes.push(.{ .frame = 0, .on = true, .lane = 1, .pitch = 84, .velocity = 100, .drum = false });
    for (0..2) |_| v.process(&how, &.{&notes}, &out, 16);
    for (0..4) |k| try equal(0, at(&out, 4, k, 15));
    // Whoever held them is gone.
    v.clear();
    notes.clear();
    v.process(&how, &.{&notes}, &out, 16);
    try equal(2, at(&out, 0, of[2], 15));
}

/// How often a sound rises through its middle. Small steps on the way do not
/// count.
fn rises(x: []const Pair) f32 {
    var mean: f32 = 0;
    for (x) |y| mean += y[0];
    mean /= @floatFromInt(x.len);
    var most: f32 = 0;
    for (x) |y| most = @max(most, @abs(y[0] - mean));
    var n: f32 = 0;
    var low = false;
    for (x) |y| {
        if (y[0] < mean - 0.1 * most) low = true;
        if (low and y[0] > mean + 0.1 * most) {
            n += 1;
            low = false;
        }
    }
    return n;
}
test "the lever of the SH-101 moves its pitch, its filter and its LFO" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    const Way = enum { still, bend, open, shake };
    var pitch: [4]f32 = undefined;
    var loud: [4]f32 = undefined;
    var wobble: [4]f32 = undefined;
    for (std.enums.values(Way), 0..) |way, i| {
        const m = try Module.create(alloc, .sh101, 1, 48000);
        defer m.release();
        for ([_]struct { []const u8, i32 }{ .{ "BEND VCO", if (way == .bend) 12 else 0 }, .{ "BEND VCF", if (way == .open) 100 else 0 }, .{ "MOD LFO", if (way == .shake) 60 else 0 }, .{ "SUB", 0 }, .{ "VCA", 1 }, .{ "AGE", 0 }, .{ "RESO", 0 }, .{ "LFO HZ", 600 } }) |x| try expect(m.setNamed(x[0], x[1]));
        var notes = sig.Notes{};
        _ = notes.push(.{ .frame = 0, .on = true, .lane = 0, .pitch = 48, .velocity = 100, .drum = false });
        _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.bend, .value = if (way == .shake) 0 else 1 });
        _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.modulation, .value = if (way == .shake) 1 else 0 });
        h.in = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = true };
        h.in.notes[0] = &notes;
        var heard: [24000]Pair = undefined;
        for (0..heard.len / 64) |n| {
            m.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 }, 0, 64);
            @memcpy(heard[n * 64 ..][0..64], &m.out[0].audio.data[0]);
            h.in.rewired = false;
            notes.clear();
        }
        const x = heard[4800..];
        pitch[i] = rises(x);
        loud[i] = 0;
        for (x) |y| loud[i] += y[0] * y[0];
        // How much the number of periods differs from one stretch to the next.
        var least: f32 = 1000;
        var most: f32 = 0;
        for (0..16) |k| {
            const n = rises(x[k * 1200 ..][0..1200]);
            least = @min(least, n);
            most = @max(most, n);
        }
        wobble[i] = most - least;
    }
    try near(2, pitch[1] / pitch[0], 0.03);
    try near(1, pitch[2] / pitch[0], 0.02);
    try expect(loud[2] > 1.2 * loud[0]);
    try expect(wobble[3] >= wobble[0] + 2);
}
test "Grain bends the notes of its keys" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const g = for (s.patch.modules.items) |m| {
        if (m.kind == .grain) break m;
    } else unreachable;
    s.ports[0] = .from("Keys");
    s.pickLane(1);
    var buf: [512]Pair = undefined;
    _ = s.engine.inbox.push(.{ .time = 0, .port = 0, .move = .{ .number = midi.bend, .value = -0.5 } });
    s.engine.render(&buf);
    try equal(-1, g.state.grain.engine.bend);
    // Its drums stay as they are.
    s.pickLane(3);
    _ = s.engine.inbox.push(.{ .time = 0, .port = 0, .move = .{ .number = midi.bend, .value = 1 } });
    s.engine.render(&buf);
    try equal(-1, g.state.grain.engine.bend);
    _ = s.engine.inbox.push(.{ .time = 0, .port = 0, .move = .{ .number = midi.bend, .value = 0 } });
    s.engine.render(&buf);
    try equal(0, g.state.grain.engine.bend);
}
test "Wolf 16 bends the sound that plays" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .wolf16, 1, 48000);
    defer m.release();
    // Every hundred samples it rises once.
    const wave = try alloc.alloc(f32, 48000);
    defer alloc.free(wave);
    for (wave, 0..) |*y, i| y.* = 0.5 * @sin(std.math.tau * 0.01 * @as(f32, @floatFromInt(i % 100)));
    Session.setSample(m, try .init(alloc, "Tone", 48000, wave));
    var notes = sig.Notes{};
    h.in = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = true };
    h.in.notes[0] = &notes;
    _ = notes.push(.{ .frame = 0, .on = true, .lane = 0, .pitch = 60, .velocity = 100, .drum = false });
    // Up, down, where it was, and once more up until its cable is gone.
    for ([_]?f32{ null, 1, -0.5, 0, 1, null }, [_]f32{ 0, 2, -1, 0, 2, 0 }, 0..) |to, half_steps, k| {
        if (to) |v| _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.bend, .value = v });
        if (k == 5) {
            h.in.rewired = true;
            _ = notes.push(.{ .frame = 1, .on = true, .lane = 0, .pitch = 60, .velocity = 100, .drum = false });
        }
        var heard: [6400]Pair = undefined;
        for (0..heard.len / 64) |n| {
            m.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 }, 0, 64);
            @memcpy(heard[n * 64 ..][0..64], &m.out[0].audio.data[0]);
            h.in.rewired = false;
            notes.clear();
        }
        errdefer std.debug.print("stretch {d}\n", .{k});
        // Its beginning fades in.
        try near(64 * @exp2(half_steps / 12), rises(&heard), 2.5);
    }
}

test "MPE member gestures isolate unisons on channel ten and expose timbre slide and release" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    const zone = midi.Mpe.Zone{ .mode = .lower, .range = 24 };
    t.hears[0].store(zone.mask(), .monotonic);
    t.zone.store(@bitCast(zone), .release);
    t.tenth.store(Track.drum_lane, .monotonic);
    const n = x.play(&.{
        .{ .frame = 0, .port = 0, .channel = 9, .move = .{ .number = midi.bend, .value = 0.5 } },
        .{ .frame = 1, .port = 0, .channel = 9, .on = true, .pitch = 60, .velocity = 100 },
        .{ .frame = 1, .port = 0, .channel = 2, .on = true, .pitch = 60, .velocity = 90 },
        .{ .frame = 3, .port = 0, .channel = 2, .move = .{ .number = midi.pressure, .value = 0.3 } },
        .{ .frame = 4, .port = 0, .channel = 9, .move = .{ .number = 74, .value = 0.6 } },
        .{ .frame = 5, .port = 0, .channel = 2, .move = .{ .number = 73, .value = 0.8 } },
        .{ .frame = 8, .port = 0, .channel = 9, .pitch = 60, .velocity = 55 },
        .{ .frame = 13, .port = 0, .channel = 2, .pitch = 60, .velocity = 20 },
    });
    try equal(4, n.count);
    try equal(0, t.touches);
    try equal(0, t.total);
    try expect(!n.items[0].drum and n.items[0].member.channel == 9);
    try expect(n.items[0].member.id != n.items[1].member.id);
    try equal(n.items[0].member, n.items[2].member);
    try equal(n.items[1].member, n.items[3].member);
    var voices = Voices{};
    var out: [9]sig.Signal = @splat(.silent(.cv));
    voices.process(&.{ .used = 2, .glide = 1, .legato = false }, &.{n}, &out, 16);
    try equal(1, out[0].cv.data[0][2]);
    try equal(0, out[0].cv.data[1][2]);
    try equal(0, out[4].cv.data[0][6]);
    try equal(0.3, out[4].cv.data[1][6]);
    try equal(0.6, out[6].cv.data[0][6]);
    try equal(0.8, out[7].cv.data[1][6]);
    try equal(0, out[1].cv.data[0][9]);
    try equal(1, out[1].cv.data[1][9]);
    try near(@as(f32, 55.0 / 127.0), out[8].cv.data[0][9], 1e-5);
    try equal(0, out[1].cv.data[1][14]);
}

test "MPE records complete gestures and replays their member, release and attack state" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    const zone = midi.Mpe.Zone{ .mode = .upper, .range = 12, .members = 3 };
    t.hears[0].store(zone.mask(), .monotonic);
    t.zone.store(@bitCast(zone), .release);
    t.recording.store(true, .release);
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .sequencer = false, .id = 42 };
    t.queued.store(c.id, .monotonic);
    t.exchange.publish(c);
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = true, .position = 0, .increment = 1, .frames = 64, .live = &.{
        .{ .frame = 0, .port = 0, .channel = 14, .move = .{ .number = 74, .value = 0.2 } },
        .{ .frame = 0, .port = 0, .channel = 14, .pitch = 50, .on = true, .velocity = 100 },
        .{ .frame = 5, .port = 0, .channel = 14, .move = .{ .number = midi.bend, .value = -0.25 } },
        .{ .frame = 15, .port = 0, .channel = 14, .move = .{ .number = 74, .value = 0.8 } },
        .{ .frame = 25, .port = 0, .channel = 14, .pitch = 50, .velocity = 71 },
    } };
    t.process(x.m.out, &ctx);
    const take = t.takes.pop().?.note;
    try equal(3, take.expression.count);
    try equal(71, take.expression.release);
    try equal(14, take.expression.member.channel);
    try equal(25, take.end);
    try expect(c.addGesture(.{ .start = 0, .length = 25, .pitch = take.pitch, .velocity = take.velocity, .lane = take.lane }, &take.expression));
    t.exchange.publish(c);
    ctx.live = &.{};
    ctx.frames = 10;
    t.process(x.m.out, &ctx);
    const events = &x.m.out[Track.all].notes;
    try equal(1, events.count);
    try equal(take.expression.member, events.items[0].member);
    try near(@as(f32, 0.2), events.turned[2].value, 0.001);
    try equal(5, events.turned[4].frame);
    try near(@as(f32, -0.25), events.turned[4].value, 0.001);
    ctx.jump = false;
    ctx.position = 10;
    t.process(x.m.out, &ctx);
    try near(@as(f32, 0.6), events.turned[0].value, 0.001);
    try equal(5, events.turned[1].frame);
    try near(@as(f32, 0.8), events.turned[1].value, 0.001);
    ctx.position = 20;
    t.process(x.m.out, &ctx);
    try equal(1, events.count);
    try expect(!events.items[0].on);
    try equal(5, events.items[0].frame);
    try equal(71, events.items[0].velocity);
    try equal(0, t.total);
}

test "MPE hardware output preserves member number, channel pressure and release bytes" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.ports[0] = .from("Keys");
    s.strip().source.zone = .{ .mode = .lower };
    s.arm();
    const e = &s.engine;
    e.sending.store(true, .release);
    e.time = .{ .now = 128, .heard = 1000, .frame = 2 };
    try expect(e.inbox.push(.{ .time = 2, .on = true, .pitch = 61, .velocity = 92, .port = 0, .channel = 9 }));
    try expect(e.inbox.push(.{ .time = 10, .port = 0, .channel = 9, .move = .{ .number = midi.pressure, .value = 1 } }));
    try expect(e.inbox.push(.{ .time = 20, .port = 0, .channel = 9, .move = .{ .number = midi.bend, .value = -1 } }));
    try expect(e.inbox.push(.{ .time = 50, .port = 0, .channel = 9, .pitch = 61, .velocity = 45 }));
    var buf: [64]Pair = undefined;
    e.render(&buf);
    var seen: usize = 0;
    const want = [_][3]u8{ .{ 0x99, 61, 92 }, .{ 0xd9, 127, 0 }, .{ 0xe9, 0, 0 }, .{ 0x89, 61, 45 } };
    while (e.outbox.pop()) |m| {
        if (seen == 0 and m.message[0] != 0x99) continue;
        try expect(seen < want.len);
        try equal(want[seen], m.message);
        seen += 1;
    }
    try equal(want.len, seen);
}

test "MPE a cable preserves the original ID for gestures, release and unplug after a collision" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    const z = midi.Mpe.Zone{ .mode = .lower };
    t.hears[0].store(z.mask(), .monotonic);
    t.hears[sig.cable].store(0xffff, .monotonic);
    t.zone.store(@bitCast(z), .release);
    const source = x.key(0, 2, true, 64)[0].member;
    var incoming = sig.Notes{};
    const key_event = sig.Note{ .frame = 0, .pitch = 64, .velocity = 95, .lane = 0, .drum = false, .on = true, .member = source };
    for ([_]bool{ false, true }) |unplug| {
        incoming.clear();
        _ = incoming.push(key_event);
        _ = incoming.turn(.{ .frame = 6, .number = 74, .value = 0.75, .pitch = 64, .lane = 0, .member = source });
        t.feed(&incoming, 0);
        const n = x.play(&.{});
        try equal(1, n.count);
        const local = n.items[0].member;
        try expect(local != source);
        try equal(0.75, n.moves()[n.turns - 1].value);
        try equal(local, n.moves()[n.turns - 1].member);
        if (unplug) {
            t.unplug();
        } else {
            incoming.clear();
            var end = key_event;
            end.on = false;
            _ = incoming.push(end);
            t.feed(&incoming, 0);
        }
        const off = x.play(&.{});
        try equal(1, off.count);
        try equal(local, off.items[0].member);
        try expect(!off.items[0].on);
    }
    try equal(source, x.key(0, 2, false, 64)[0].member);
    try equal(0, t.total);
}

test "a track is not bent any more once MPE is turned on" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    t.hears[0].store(0xffff, .monotonic);
    // MPE is off, the controller already sends per-note bends on its member channels.
    _ = x.turn(0, 2, midi.bend, 0.5);
    const zone = midi.Mpe.Zone{ .mode = .lower };
    t.hears[0].store(zone.mask(), .monotonic);
    t.zone.store(@bitCast(zone), .release);
    // The finger comes back to the middle on its own channel.
    _ = x.turn(0, 2, midi.bend, 0);
    try equal(0, t.wheels[0][midi.bend].given);
}

test "a key that is held while MPE is turned on still ends outside" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.ports[0] = .from("Keys");
    const i = s.open.strip;
    s.arm();
    const e = &s.engine;
    // Make the track use a channel that is not the manager's.
    s.strips.items[i].module.state.track.number.store(1, .monotonic);
    e.sending.store(true, .release);
    try expect(e.inbox.push(.{ .time = 0, .on = true, .pitch = 61, .velocity = 92, .port = 0, .channel = 0 }));
    var buf: [64]Pair = undefined;
    e.render(&buf);
    s.strip().source.zone = .{ .mode = .lower };
    s.arm();
    e.render(&buf);
    try expect(e.inbox.push(.{ .time = 0, .on = false, .pitch = 61, .port = 0, .channel = 0 }));
    e.render(&buf);
    e.render(&buf);
    var held: [16]i32 = @splat(0);
    while (e.outbox.pop()) |m| {
        if (m.message[0] & 0xf0 == 0x90) held[m.message[0] & 15] += 1;
        if (m.message[0] & 0xf0 == 0x80) held[m.message[0] & 15] -= 1;
    }
    for (held) |h| try equal(0, h);
}

test "the next note on an MPE channel begins with the bend that the channel has" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    const zone = midi.Mpe.Zone{ .mode = .lower };
    t.hears[0].store(zone.mask(), .monotonic);
    t.zone.store(@bitCast(zone), .release);
    const n = x.play(&.{
        .{ .frame = 0, .port = 0, .channel = 2, .on = true, .pitch = 60, .velocity = 90 },
        .{ .frame = 5, .port = 0, .channel = 2, .move = .{ .number = midi.bend, .value = 0.5 } },
        .{ .frame = 9, .port = 0, .channel = 2, .on = true, .pitch = 64, .velocity = 90 },
    });
    var last: f32 = -9;
    for (n.moves()) |m| if (m.number == midi.bend) {
        last = m.value;
    };
    try equal(0.5, last);
}

test "the pedal comes up while the MPE gestures of many notes move" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    t.hears[0].store(0xffff, .monotonic);
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .sequencer = false, .id = 42 };
    for (0..17) |i| {
        var g = midi.Mpe.Gesture{ .member = .{ .id = @intCast(i + 1), .channel = @intCast(1 + i % 15) } };
        for (midi.Mpe.axes) |a| {
            g.put(.{ .axis = a, .at = 0, .value = 0 });
            g.put(.{ .axis = a, .at = 65535, .value = 16383 });
        }
        try expect(c.addGesture(.{ .start = 0, .length = 1000, .pitch = @intCast(40 + i), .velocity = 90, .lane = 0 }, &g));
    }
    t.queued.store(c.id, .monotonic);
    t.exchange.publish(c);
    _ = x.turn(0, 0, midi.pedal, 1);
    _ = x.key(0, 0, true, 90);
    _ = x.key(0, 0, false, 90);
    try expect(t.pedals[0].keeps(0, 90));
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = true, .position = 0, .increment = 0.04, .frames = 64, .live = &.{} };
    const Step = struct { on: ?bool = null, pedal: ?f32 = null };
    for ([_]Step{ .{}, .{ .pedal = 0 }, .{}, .{} }) |s| {
        const live = [_]sig.Live{if (s.pedal) |v| .{ .frame = 9, .port = 0, .channel = 0, .move = .{ .number = midi.pedal, .value = v } } else .{ .frame = 9, .port = 0, .channel = 0, .on = s.on orelse false, .pitch = 90, .velocity = if (s.on orelse false) 80 else 0 }};
        ctx.live = if (s.on == null and s.pedal == null) &.{} else &live;
        t.process(x.m.out, &ctx);
        ctx.jump = false;
        ctx.position += 64 * 0.04;
    }
    try expect(!t.pedals[0].keeps(0, 90));
}

test "ten fingers on an MPE controller leave no note behind at a large buffer" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.ports[0] = .from("Keys");
    s.strip().source.zone = .{ .mode = .lower };
    s.arm();
    const e = &s.engine;
    var buf: [2048]Pair = undefined;
    for (0..10) |f| try expect(e.inbox.push(.{ .time = 0, .on = true, .pitch = @intCast(50 + f), .velocity = 92, .port = 0, .channel = @intCast(1 + f) }));
    e.render(&buf);
    // 200 messages a second for each of three axes of ten fingers: 256 in 2048 frames.
    for (0..47) |b| { // two seconds
        for (0..256) |i| {
            _ = e.inbox.push(.{ .time = 0, .port = 0, .channel = @intCast(1 + i % 10), .move = .{ .number = ([_]u8{ midi.bend, midi.pressure, 74 })[i / 10 % 3], .value = @as(f32, @floatFromInt((b * 256 + i) % 100)) / 100 } });
        }
        if (b == 46) for (0..10) |f| {
            _ = e.inbox.push(.{ .time = 0, .pitch = @intCast(50 + f), .port = 0, .channel = @intCast(1 + f) });
        };
        e.render(&buf);
    }
    for (0..40) |_| e.render(&buf);
    try equal(0, s.strip().module.state.track.touches);
}

test "an MPE note over a cable keeps its first bend when another ends on the same frame" {
    const x = try Solo.init();
    defer x.m.release();
    const t = x.m.state.track;
    t.hears[sig.cable].store(0xffff, .monotonic);
    const a = midi.Mpe.Member{ .id = 1, .channel = 3 };
    const b = midi.Mpe.Member{ .id = 2, .channel = 3 };
    var in = sig.Notes{};
    _ = in.push(.{ .frame = 0, .pitch = 64, .velocity = 95, .lane = 0, .drum = false, .on = true, .member = a });
    t.feed(&in, 0);
    _ = x.play(&.{});
    in.clear();
    _ = in.push(.{ .frame = 4, .pitch = 64, .velocity = 0, .lane = 0, .drum = false, .on = false, .member = a });
    _ = in.push(.{ .frame = 4, .pitch = 66, .velocity = 95, .lane = 0, .drum = false, .on = true, .member = b });
    _ = in.turn(.{ .frame = 4, .number = midi.bend, .value = 0.5, .pitch = 66, .lane = 0, .member = b });
    t.feed(&in, 0);
    const n = x.play(&.{});
    var last: f32 = -9;
    for (n.moves()) |m| if (m.number == midi.bend) {
        last = m.value;
    };
    try equal(0.5, last);
}

test "later notes on a key end outside after MPE was turned on and off" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.ports[0] = .from("Keys");
    s.strip().module.state.track.number.store(1, .monotonic);
    s.arm();
    const e = &s.engine;
    e.sending.store(true, .release);
    var buf: [64]Pair = undefined;
    try expect(e.inbox.push(.{ .time = 0, .on = true, .pitch = 61, .velocity = 92, .port = 0 }));
    e.render(&buf);
    s.strip().source.zone = .{ .mode = .lower };
    s.arm();
    e.render(&buf);
    try expect(e.inbox.push(.{ .time = 0, .pitch = 61, .port = 0 }));
    e.render(&buf);
    s.strip().source.zone = .{};
    s.arm();
    e.render(&buf);
    while (e.outbox.pop()) |_| {}
    for ([_]bool{ true, false }) |on| {
        try expect(e.inbox.push(.{ .time = 0, .on = on, .pitch = 61, .velocity = 92, .port = 0 }));
        e.render(&buf);
    }
    var last: u8 = 0;
    while (e.outbox.pop()) |m| if (m.message[0] < 0xa0) {
        last = m.message[0];
    };
    try equal(0x83, last);
}
/// What the voices give out for one key that is held as hard as this.
fn pressed(how: *const Voices.Manner, key: ?u7, value: f32, before: bool) [6]sig.Signal {
    var v = Voices{};
    var out: [6]sig.Signal = @splat(.silent(.cv));
    var notes = sig.Notes{};
    const t = sig.Turn{ .frame = 0, .lane = 0, .number = midi.pressure, .value = value, .pitch = key };
    if (before) _ = notes.turn(t);
    _ = notes.push(.{ .frame = 0, .on = true, .lane = 0, .pitch = 60, .velocity = 127, .drum = false });
    v.process(how, &.{&notes}, &out, 16);
    notes.clear();
    if (!before) _ = notes.turn(t);
    for (0..40) |_| {
        v.process(how, &.{&notes}, &out, 64);
        notes.clear();
    }
    return out;
}
test "voices feel a key and the whole keyboard alike, softly or firmly, and sway when they are pressed" {
    var how = Voices.Manner{ .used = 1, .glide = 1, .legato = false, .bend = 0.5, .reach = 1 };
    for ([_]?u7{ 60, null }) |key| {
        try near(0.25, pressed(&how, key, 0.25, false)[4].cv.data[0][15], 0.001);
        // A light finger is enough, or a heavy one is needed.
        how.curve = 0.5;
        try near(0.5, pressed(&how, key, 0.25, false)[4].cv.data[0][15], 0.001);
        how.curve = 2;
        try near(0.0625, pressed(&how, key, 0.25, false)[4].cv.data[0][15], 0.001);
        how.curve = 1;
        // The end of the way stays the end.
        try near(1, pressed(&how, key, 1, false)[4].cv.data[0][15], 0.001);
    }
    try equal(0, pressed(&how, 61, 1, false)[4].cv.data[0][15]);
    how.sway = 0.1;
    how.pace = 1.0 / 64.0;
    for ([_]struct { f32, f32 }{ .{ 0, 0 }, .{ 0.5, 0.05 }, .{ 1, 0.1 } }) |x| {
        const out = pressed(&how, 60, x[0], false);
        var most: f32 = -9;
        var least: f32 = 9;
        for (out[0].cv.data[0][0..64]) |y| {
            most = @max(most, y);
            least = @min(least, y);
        }
        try near(x[1], most, 0.001);
        try near(-x[1], least, 0.001);
    }
}
test "a key that is held down harder opens the filter of the SH-101" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    var loud: [4]f32 = undefined;
    for (&loud, [_]struct { i32, ?u7, f32 }{ .{ 100, null, 0 }, .{ 100, 48, 1 }, .{ 100, null, 1 }, .{ 0, 48, 1 } }) |*to, how| {
        const m = try Module.create(alloc, .sh101, 1, 48000);
        defer m.release();
        for ([_]struct { []const u8, i32 }{ .{ "PRESS", how[0] }, .{ "VCA", 1 }, .{ "AGE", 0 }, .{ "RESO", 0 } }) |x| try expect(m.setNamed(x[0], x[1]));
        var notes = sig.Notes{};
        _ = notes.push(.{ .frame = 0, .on = true, .lane = 0, .pitch = 48, .velocity = 100, .drum = false });
        h.in = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = true };
        h.in.notes[0] = &notes;
        to.* = 0;
        for (0..300) |n| {
            m.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 }, 0, 64);
            h.in.rewired = false;
            notes.clear();
            if (n == 0) _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.pressure, .value = how[2], .pitch = how[1] });
            if (n > 100) for (m.out[0].audio.data[0]) |y| {
                to.* += y[0] * y[0];
            };
        }
    }
    try expect(loud[1] > 1.1 * loud[0]);
    try near(loud[1], loud[2], 0.001 * loud[1]);
    try near(loud[0], loud[3], 0.001 * loud[0]);
}
test "a plug-in hears how hard a key is held once the key is down" {
    const Plugin = Module.Plugin;
    const fake = @import("plugin/fake.zig");
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    for (std.enums.values(Plugin.Format)) |f| {
        try fake.reset();
        const m = try Module.create(alloc, .plugin, 1, 48000);
        defer m.release();
        try m.state.plugin.load(m, &fake.entry(f, .instrument));
        var notes = sig.Notes{};
        h.in = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        h.in.notes[0] = &notes;
        _ = notes.push(.{ .frame = 5, .on = true, .lane = 0, .pitch = 48, .velocity = 100, .drum = false });
        _ = notes.turn(.{ .frame = 5, .lane = 0, .number = midi.pressure, .value = 1, .pitch = 48 });
        _ = notes.turn(.{ .frame = 7, .lane = 0, .number = midi.pressure, .value = 0.5 });
        m.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 }, 0, 64);
        const b = fake.body(0);
        try equal(1, b.count);
        // This one, as a VST3, has no setting for the pressure of all keys.
        const both = f != .vst3;
        try equal(@as(usize, if (both) 2 else 1), b.turns);
        try equal(48, b.wheels[0].pitch);
        try near(1, b.wheels[0].value, 0.001);
        if (both) try near(0.5, b.wheels[1].value, 0.005);
        if (both) try equal(null, b.wheels[1].pitch);
        try equal(null, b.fault);
    }
}
