//! What is recorded on a MIDI track, from the hand into the clip and back.
const std = @import("std");
const midi = @import("midi");
const sig = @import("../rack/signal.zig");
const Track = @import("../rack/track.zig");
const Module = @import("../rack/module.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Curves = Track.Curves;
const Wheel = Curves.Wheel;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

const bend = Wheel.of(0, midi.bend, null);
const lever = Wheel.of(0, midi.modulation, null);
const foot = Wheel.of(0, midi.pedal, null);
/// Frames for each tick, and ticks from a sound's way out to the ear and back.
const per = 25;
const late = 28;
const Move = struct { tick: i64, wheel: Wheel, value: f32 };
/// The first track of a session by itself, with a device that plays it.
const Desk = struct {
    s: *Session,
    m: *Module,
    frame: usize = 0,
    jump: bool = true,
    /// What the track has told its instruments since the last call.
    seen: std.ArrayList(Move) = .empty,

    fn init() !Desk {
        const s = try Session.create(alloc, 48000);
        s.engine.tempo.store(120, .monotonic);
        s.ports[0] = .from("Keys");
        s.arm();
        // One bar.
        s.setLength(16);
        return .{ .s = s, .m = s.strips.items[0].module };
    }
    fn deinit(d: *Desk) void {
        d.seen.deinit(alloc);
        d.s.destroy();
    }
    fn clip(d: *const Desk) *Track.Clip {
        return &d.s.slot().?.clip;
    }
    fn curve(d: *const Desk, w: Wheel) []const Curves.Point {
        return d.clip().curves.of(w);
    }
    fn block(d: *Desk, frames: usize, live: []const sig.Live) !void {
        const playing = d.s.engine.playing.load(.monotonic);
        d.m.state.track.process(&d.m.out, &.{ .rate = 48000, .tempo = 120, .playing = playing, .jump = playing and d.jump, .position = @as(f64, @floatFromInt(d.frame)) / per, .increment = 1.0 / @as(f64, per), .frames = frames, .live = live });
        d.jump = !playing;
        for (d.m.out[Track.all].notes.moves()) |*t| try d.seen.append(alloc, .{ .tick = @intCast((d.frame + t.frame) / per), .wheel = .of(@intCast(t.lane), t.number, t.pitch), .value = t.value });
        if (playing) d.frame += frames;
    }
    /// Until the player hears a tick of the song, with what he does meanwhile.
    fn hear(d: *Desk, tick: i64, moves: []const Move) !void {
        d.seen.clearRetainingCapacity();
        const end: usize = @intCast((tick + late) * per);
        while (d.frame < end) {
            const frames = @min(64, end - d.frame);
            var live: [16]sig.Live = undefined;
            var n: usize = 0;
            for (moves) |x| {
                const at: usize = @intCast((x.tick + late) * per);
                if (at < d.frame or at >= d.frame + frames) continue;
                live[n] = .{ .frame = @intCast(at - d.frame), .late = late * per, .port = 0, .move = .{ .number = x.wheel.number(), .value = x.value, .pitch = x.wheel.key() } };
                n += 1;
            }
            try d.block(frames, live[0..n]);
            // The window looks sixty times in a second.
            if (d.frame / 800 != (d.frame - frames) / 800) _ = d.s.collect();
        }
        _ = d.s.collect();
    }
    fn stands(d: *const Desk, w: Wheel, want: []const [2]i32) !void {
        const got = d.curve(w);
        for (got, 0..) |p, i| {
            if (i < want.len and p.at == want[i][0] and @abs(p.value - want[i][1]) <= 1) continue;
            std.debug.print("corner {d} is at {d}, {d}\n", .{ i, p.at, p.value });
            return error.TestExpectedEqual;
        }
        try equal(want.len, got.len);
    }
};
test "a movement is written down where the player heard it, and played the same" {
    var prng = std.Random.DefaultPrng.init(3);
    const r = prng.random();
    for (0..12) |round| {
        var d = try Desk.init();
        defer d.deinit();
        const w = ([_]Wheel{ bend, lever, .of(0, midi.pressure, null), .of(0, midi.pressure, 61) })[round % 4];
        const fine: f32 = if (w == bend) 8192 else 127;
        try d.s.record();
        try expect(d.s.recording());
        // One time around the clip: up and down, and between that at rest.
        var moves: std.ArrayList(Move) = .empty;
        defer moves.deinit(alloc);
        var tick: i64 = 60;
        while (tick < 3000) : (tick += r.intRangeAtMost(i64, 0, 300)) {
            const long = r.intRangeAtMost(i64, 120, 800);
            const high = (if (w == bend) r.float(f32) * 2 - 1 else r.float(f32));
            const from = tick;
            while (tick < from + long) : (tick += r.intRangeAtMost(i64, 10, 24)) {
                const phase = @as(f32, @floatFromInt(tick - from + 5)) / @as(f32, @floatFromInt(long + 5));
                const x = high * @sin(phase * std.math.pi);
                try moves.append(alloc, .{ .tick = tick, .wheel = w, .value = @round(x * x * std.math.sign(x) * fine) / fine });
            }
            try moves.append(alloc, .{ .tick = tick, .wheel = w, .value = 0 });
        }
        try d.hear(3840, moves.items);
        try d.s.record();
        try d.hear(3841, &.{});
        try expect(d.s.scribe.pens.items.len == 0 and !d.s.recording());
        const curve = d.curve(w);
        for (moves.items) |x| try near(x.value * 8192, @as(f32, @floatCast(Curves.at(curve, @floatFromInt(x.tick)))), 42);
        try expect(curve.len < moves.items.len);
        // The next time around, the clip does it by itself.
        try d.hear(3840 * 2 - late, &.{});
        try expect(d.seen.items.len > 50);
        for (d.seen.items) |x| {
            const at = @mod(x.tick, 3840);
            const k = for (moves.items, 0..) |m, k| {
                if (m.tick > at) break k;
            } else moves.items.len;
            const a = if (k > 0) moves.items[k - 1] else Move{ .tick = 0, .wheel = w, .value = 0 };
            const b = if (k < moves.items.len) moves.items[k] else a;
            // Between two messages it takes the straight way, and during a rest none.
            try expect(x.value >= @min(a.value, b.value) - 0.03 and x.value <= @max(a.value, b.value) + 0.03);
        }
    }
}
test "a wheel is recorded over what was there, and only as long as somebody holds it" {
    var d = try Desk.init();
    defer d.deinit();
    try d.s.record();
    // A pedal, a lever that stays where it is, and a bend across the end of the clip.
    try d.hear(4100, &.{
        .{ .tick = 100, .wheel = foot, .value = 1 },     .{ .tick = 400, .wheel = foot, .value = 0 },
        .{ .tick = 1000, .wheel = lever, .value = 0.5 }, .{ .tick = 1020, .wheel = lever, .value = 1 },
        .{ .tick = 3800, .wheel = bend, .value = -0.5 }, .{ .tick = 3820, .wheel = bend, .value = -1 },
        .{ .tick = 4000, .wheel = bend, .value = 0 },
    });
    try d.stands(foot, &.{ .{ 99, 0 }, .{ 100, 8192 }, .{ 400, 0 } });
    // It was at rest before, for that is where a lever is unless somebody knows better.
    try d.stands(lever, &.{ .{ 999, 0 }, .{ 1000, 4096 }, .{ 1020, 8192 } });
    try d.stands(bend, &.{ .{ 0, -8192 }, .{ 159, -8192 }, .{ 160, 0 }, .{ 3799, 0 }, .{ 3800, -4096 }, .{ 3820, -8192 } });
    try equal(3 + 3 + 6, d.clip().curves.count);
    // The second time around: the pedal in the middle of what was recorded, and
    // the lever until the recording ends.
    try d.hear(3840 + 1500, &.{
        .{ .tick = 3840 + 300, .wheel = foot, .value = 1 },      .{ .tick = 3840 + 350, .wheel = foot, .value = 0 },
        .{ .tick = 3840 + 1200, .wheel = lever, .value = 0.25 },
    });
    // Its movement goes on to the end of the clip, as long as nobody stops it.
    try d.stands(lever, &.{ .{ 999, 0 }, .{ 1000, 4096 }, .{ 1020, 8192 }, .{ 1199, 8192 }, .{ 1200, 2048 } });
    try d.s.record();
    try d.hear(3840 + 1600, &.{.{ .tick = 3840 + 1550, .wheel = lever, .value = 0.75 }});
    // Where the foot let go, the old curve goes on.
    try d.stands(foot, &.{ .{ 99, 0 }, .{ 100, 8192 }, .{ 350, 0 }, .{ 351, 8192 }, .{ 400, 0 } });
    const end = d.curve(lever);
    try expect(end.len == 7 and end[4].value == 2048 and end[5].value == 2048 and end[6].value == 8192);
    // The buffer that was on its way as Record was pressed still belongs to it.
    try expect(end[5].at >= 1500 and end[5].at < 1540 and end[6].at == end[5].at + 1);
    try equal(0, d.s.scribe.pens.items.len);
    try expect(d.s.scribe.belated and !d.s.scribe.brimful and d.s.scribe.began.? == bend);
}
test "a clip that is full says so, and what was held before the recording is no part of it" {
    var d = try Desk.init();
    defer d.deinit();
    const c = &d.clip().curves;
    var many: [Curves.most]Curves.Point = undefined;
    for (&many, 0..) |*p, i| p.* = .{ .at = @intCast(i), .value = 0, .wheel = .of(3, 7, null) };
    try expect(c.put(.of(3, 7, null), many[0 .. Curves.most - 3]));
    d.s.launch(d.s.open);
    try d.hear(500, &.{.{ .tick = 200, .wheel = bend, .value = 0.5 }});
    try d.s.record();
    try d.hear(700, &.{.{ .tick = 600, .wheel = bend, .value = 0 }});
    try expect(d.curve(bend).len == 0 and !d.s.scribe.brimful);
    try d.hear(3000, &.{ .{ .tick = 1000, .wheel = foot, .value = 1 }, .{ .tick = 2000, .wheel = foot, .value = 0 }, .{ .tick = 2200, .wheel = foot, .value = 1 }, .{ .tick = 2400, .wheel = foot, .value = 0 } });
    // The second press has no room any more. Up to there it stays as it was.
    try expect(d.s.scribe.brimful and d.s.scribe.pens.items.len == 0);
    try d.stands(foot, &.{ .{ 999, 0 }, .{ 1000, 8192 }, .{ 2000, 0 } });
}
test "a project keeps its wheels, and nonsense about them is refused" {
    var d = try Desk.init();
    defer d.deinit();
    const c = &d.clip().curves;
    const touch = Wheel.of(2, midi.pressure, 64);
    try expect(c.draw(bend, 0, 3840, 100, -8192, 200, 8192) and c.draw(touch, 0, 3840, 5, 4096, 5, 4096) and c.draw(foot, 0, 3840, 0, 8192, 50, 8192));
    const text = try Project.write(alloc, d.s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    try expect(c.count > 8 and Curves.same(c.all(), other.slot().?.clip.curves.all()));
    // A copy has them as well, and Clear takes them away.
    try other.copyClip();
    try expect(Curves.same(c.all(), other.slot().?.clip.curves.all()));
    other.clearPlayed();
    try equal(0, other.slot().?.clip.curves.count);
    const good = "\"wheels\":[{\"lane\":0,\"number\":64";
    try expect(std.mem.find(u8, text, good) != null);
    for ([_][]const u8{
        "\"wheels\":[{\"lane\":4,\"number\":64",
        "\"wheels\":[{\"lane\":0,\"number\":130",
        "\"wheels\":[{\"lane\":-1,\"number\":64",
        "\"wheels\":[{\"lane\":0,\"number\":129",
        "\"wheels\":[{\"lane\":0,\"number\":64,\"corners\":[[5,1],[5,2]]},{\"lane\":0,\"number\":1",
        "\"wheels\":[{\"lane\":0,\"number\":64,\"corners\":[[-5,1]]},{\"lane\":0,\"number\":1",
        "\"wheels\":[{\"lane\":0,\"number\":64,\"corners\":[[245760,1]]},{\"lane\":0,\"number\":1",
        "\"wheels\":[{\"lane\":0,\"number\":64,\"key\":3,\"corners\":[[5,1]]},{\"lane\":0,\"number\":1",
    }) |bad| {
        const broken = try std.mem.replaceOwned(u8, alloc, text, good, bad);
        defer alloc.free(broken);
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, broken));
    }
    // Too much is only cut off.
    const loud = try std.mem.replaceOwned(u8, alloc, text, good, "\"wheels\":[{\"lane\":0,\"number\":2,\"corners\":[[5,-99999],[6,99999]]},{\"lane\":0,\"number\":64");
    defer alloc.free(loud);
    const cut = try Project.read(alloc, 48000, loud);
    defer cut.destroy();
    const got = cut.slot().?.clip.curves.of(.of(0, 2, null));
    try expect(got.len == 2 and got[0].value == 0 and got[1].value == 8192);
}
fn inOrder(c: *const Curves) !void {
    try expect(c.count <= Curves.most);
    for (c.all(), 0..) |p, i| {
        try expect(p.value >= p.wheel.least() and p.value <= Curves.full);
        if (i == 0) continue;
        const q = c.points[i - 1];
        const a: u16 = @bitCast(q.wheel);
        const b: u16 = @bitCast(p.wheel);
        try expect(a < b or a == b and q.at < p.at);
    }
}
fn shuffle(seed: u64) !void {
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    var d = try Desk.init();
    defer d.deinit();
    const s = d.s;
    const t = d.m.state.track;
    s.ports[1] = .from("Pads");
    try s.history.mark(s);
    const numbers = [_]u8{ midi.bend, midi.bend, midi.modulation, midi.pedal, midi.pressure, midi.pressure, 74, 38 };
    // What each device holds, and where.
    var held: [2][2][Curves.codes]f32 = @splat(@splat(@splat(0)));
    var most: usize = 0;
    var bent: usize = 0;
    for (0..40000) |step| {
        var live: [4]sig.Live = undefined;
        var n: usize = 0;
        var frame: u32 = 0;
        const frames = r.intRangeAtMost(u32, 1, 64);
        while (n < live.len and r.uintLessThan(u8, 4) == 0) : (n += 1) {
            frame = @min(frames - 1, frame + r.uintLessThan(u32, 40));
            const port = r.uintLessThan(u8, 2);
            const channel = r.uintLessThan(u4, 2);
            live[n] = .{ .frame = frame, .late = r.float(f32) * 900, .port = port, .channel = channel };
            if (r.uintLessThan(u8, 6) == 0) {
                live[n].pitch = r.intRangeAtMost(u7, 60, 63);
                live[n].on = r.boolean();
                live[n].velocity = 90;
                continue;
            }
            const number = numbers[r.uintLessThan(usize, numbers.len)];
            const key: ?u7 = if (number == midi.pressure and r.boolean()) r.intRangeAtMost(u7, 60, 62) else null;
            const value = switch (r.uintLessThan(u8, 5)) {
                0, 1 => 0,
                2 => 1,
                else => @round(r.float(f32) * 127) / 127,
            } * @as(f32, if (number == midi.bend and r.boolean()) -1 else 1);
            live[n].move = .{ .number = number, .value = value, .pitch = key };
            held[port][channel][Wheel.of(0, number, key).code] = value;
        }
        try d.block(frames, live[0..n]);
        if (step % 10 == 0) {
            _ = s.collect();
            d.seen.clearRetainingCapacity();
        }
        switch (r.uintLessThan(u32, 1200)) {
            0...3 => s.record() catch {},
            4 => s.launch(.{ .strip = 0, .scene = r.uintLessThan(usize, 3) }),
            5 => s.newClip(.{ .strip = 0, .scene = r.uintLessThan(usize, 3) }) catch {},
            6 => s.removeClip(),
            7 => s.moveClip(s.open, .{ .strip = 0, .scene = r.uintLessThan(usize, 3) }) catch {},
            8, 9 => s.setLength(r.intRangeAtMost(i32, 1, 20)),
            10 => s.clearPlayed(),
            11 => s.toggle(),
            12 => s.pickLane(r.uintLessThan(usize, 4)),
            13 => Session.Ears.next(s, 0, 1),
            14 => Session.Ears.setChannel(s, 0, r.uintLessThan(u2, 3)),
            15 => {
                s.ports[1] = if (s.ports[1].len > 0) .{} else .from("Pads");
                s.arm();
            },
            16...22 => try s.history.mark(s),
            23, 24 => _ = try s.history.undo(s),
            25 => _ = try s.history.redo(s),
            26 => try s.history.amend(s),
            // The song jumps, as when another clock leads.
            27 => {
                d.frame = r.uintLessThan(usize, 400000);
                d.jump = true;
            },
            else => {},
        }
        if (step % 100 != 0) continue;
        for (s.strips.items[0].clips) |entry| if (entry) |x| {
            try inOrder(&x.body.notes.clip.curves);
            most = @max(most, x.body.notes.clip.curves.count);
        };
        for (&t.wheels) |*lane| for (lane) |*x| {
            bent += @intFromBool(x.given != 0);
        };
    }
    try expect(most > 20 and bent > 100);
    // Everybody lets go, and the song ends.
    for (&held, 0..) |*channels, port| for (channels, 0..) |*codes, channel| for (codes, 0..) |v, code| if (v != 0) {
        const w = Wheel{ .code = @intCast(code), .lane = 0 };
        if (!Curves.springs(w.number())) continue;
        try d.block(64, &.{.{ .frame = 5, .port = @intCast(port), .channel = @intCast(channel), .move = .{ .number = w.number(), .value = 0, .pitch = w.key() } }});
    };
    if (s.capture) try s.record();
    s.engine.playing.store(false, .release);
    for (0..3) |_| try d.block(64, &.{});
    _ = s.collect();
    try equal(0, s.scribe.pens.items.len);
    for (0..Track.lanes) |lane| {
        try expect(t.taken[lane].count() == 0 and t.moved[lane].count() == 0);
        for (&t.wheels[lane], 0..) |*x, code| if (Curves.springs((Wheel{ .code = @intCast(code), .lane = 0 }).number())) try expect(x.given == 0 and x.hand == 0);
    }
}
test "whatever hands and commands do, curves stay in order and no wheel stays bent" {
    for (1..5) |seed| try shuffle(seed);
}
test "whatever hands and commands do, from other starts" {
    for (5..9) |seed| try shuffle(seed);
}
